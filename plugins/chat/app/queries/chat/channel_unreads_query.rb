# frozen_string_literal: true

module Chat
  ##
  # Handles counting unread messages and mentions for a list of channels.
  # This is used for unread indicators in the chat UI. By default only the
  # channels that the user is a member of will be counted and returned in
  # the result.
  class ChannelUnreadsQuery
    # NOTE: This is arbitrary at this point in time, we may want to increase
    # or decrease this as we find performance issues.
    MAX_CHANNELS = 1000

    ##
    # @param channel_ids [Array<Integer>] The IDs of the channels to count.
    # @param user [User] The user to count for.
    # @param include_missing_memberships [Boolean] Whether to include channels
    #   that the user is not a member of. These counts will always be 0.
    # @param include_read [Boolean] Whether to include channels that the user
    #   is a member of where they have read all the messages. This overrides
    #   include_missing_memberships.
    def self.call(channel_ids:, user:, include_missing_memberships: false, include_read: true)
      unread_mentions =
        user
          .notification_feed
          .notifications(types: [::Notification.types[:chat_mention]], state: :unread)
          .to_sql

      # The CTE picks the candidate channel set up front and resolves the
      # static per-channel filters (threading_enabled, muted, and
      # last_read_message_id) into columns. Two LATERAL aggregates (unread_calc
      # and watched_calc) run once per candidate, while unread_mentions is
      # materialized once and aggregated via mention_counts instead of running
      # Notification::Feed visibility checks inside a LATERAL per candidate channel.
      #
      # The unread_count aggregate is split into three additive pieces so the
      # planner can use index-friendly filters per piece, instead of an
      # OR-bag that forces a sequential scan over every message past
      # last_read_message_id (the previous bottleneck).
      sql = <<~SQL
        WITH limited_channels AS MATERIALIZED (
          SELECT
            memberships.chat_channel_id,
            memberships.last_read_message_id,
            memberships.muted,
            chat_channels.threading_enabled
          FROM user_chat_channel_memberships AS memberships
          INNER JOIN chat_channels ON chat_channels.id = memberships.chat_channel_id
          WHERE memberships.user_id = :user_id
            AND memberships.chat_channel_id IN (:channel_ids)
          LIMIT :limit
        ),
        unread_mentions AS MATERIALIZED (
          SELECT
            #{::Notification::Feed.data_id("chat_channel_id")} AS chat_channel_id,
            #{::Notification::Feed.data_id("chat_message_id")} AS chat_message_id
          FROM (#{unread_mentions}) notifications
          WHERE EXISTS (SELECT 1 FROM limited_channels)
        ),
        mention_counts AS (
          SELECT
            lc.chat_channel_id,
            COUNT(*) AS cnt
          FROM unread_mentions um
          INNER JOIN limited_channels lc ON lc.chat_channel_id = um.chat_channel_id
          INNER JOIN chat_messages cm ON cm.id = um.chat_message_id
          LEFT JOIN chat_threads ct ON ct.id = cm.thread_id
          LEFT JOIN user_chat_thread_memberships uctm
                 ON uctm.thread_id = cm.thread_id AND uctm.user_id = :user_id
          WHERE cm.deleted_at IS NULL
            AND (
              cm.thread_id IS NULL
              OR cm.id = ct.original_message_id
              OR (NOT lc.threading_enabled AND NOT ct.force)
              OR EXISTS (
                SELECT 1 FROM chat_messages om
                WHERE om.id = ct.original_message_id AND om.deleted_at IS NULL
              )
            )
            AND (
            -- Mentions on a message in the channel stream, including replies
            -- that render inline, are read via the channel's marker. Piece
            -- (3) of unread_count below draws the same line.
            ((cm.thread_id IS NULL
               OR cm.broadcasted
               OR cm.id = ct.original_message_id
               OR (NOT lc.threading_enabled AND NOT ct.force))
              AND cm.id > COALESCE(lc.last_read_message_id, 0))
            -- Mentions inside a thread pane are read via the thread's marker.
            OR (cm.thread_id IS NOT NULL
              AND uctm.id IS NOT NULL
              AND cm.id > COALESCE(uctm.last_read_message_id, 0))
          )
          GROUP BY lc.chat_channel_id
        )
        SELECT
          lc.chat_channel_id AS channel_id,
          CASE WHEN lc.muted THEN 0 ELSE COALESCE(unread_calc.cnt, 0) END AS unread_count,
          COALESCE(mc.cnt, 0) AS mention_count,
          COALESCE(watched_calc.cnt, 0) AS watched_threads_unread_count
        FROM limited_channels lc
        LEFT JOIN LATERAL (
          SELECT
            -- (1) Standalone channel messages (not in any thread), plus
            -- broadcasted thread replies
            (
              SELECT COUNT(*)
              FROM chat_messages cm
              LEFT JOIN chat_threads ct ON ct.id = cm.thread_id
              WHERE cm.chat_channel_id = lc.chat_channel_id
                AND (cm.thread_id IS NULL OR cm.broadcasted)
                AND cm.id > COALESCE(lc.last_read_message_id, 0)
                AND cm.deleted_at IS NULL
                AND (
                  cm.thread_id IS NULL
                  OR cm.id = ct.original_message_id
                  OR (NOT lc.threading_enabled AND NOT ct.force)
                  OR EXISTS (
                    SELECT 1 FROM chat_messages om
                    WHERE om.id = ct.original_message_id AND om.deleted_at IS NULL
                  )
                )
            )
            +
            -- (2) Thread original messages, which count at the channel level.
            (
              SELECT COUNT(*)
              FROM chat_threads ct
              INNER JOIN chat_messages cm ON cm.id = ct.original_message_id
              WHERE ct.channel_id = lc.chat_channel_id
                AND ct.original_message_id > COALESCE(lc.last_read_message_id, 0)
                AND cm.deleted_at IS NULL
            )
            +
            -- (3) Thread replies that render inline in the channel stream,
            -- meaning every reply in a non-forced thread while the channel has
            -- threading disabled (see Chat::MessagesQuery). Such threads have
            -- no pane of their own, so Chat::ThreadUnreadsQuery ignores them
            -- and they are counted here instead, against the channel's own
            -- read marker, for every member the stream shows them to.
            (
              SELECT COUNT(*)
              FROM chat_threads ct
              INNER JOIN chat_messages cm
                      ON cm.thread_id = ct.id
                     AND cm.deleted_at IS NULL
              WHERE ct.channel_id = lc.chat_channel_id
                AND NOT lc.threading_enabled
                AND NOT ct.force
                AND NOT cm.broadcasted
                AND cm.id != ct.original_message_id
                AND cm.id > COALESCE(lc.last_read_message_id, 0)
                AND cm.user_id != :user_id
            ) AS cnt
        ) unread_calc ON true
        LEFT JOIN mention_counts mc ON mc.chat_channel_id = lc.chat_channel_id
        LEFT JOIN LATERAL (
          SELECT COUNT(*) AS cnt
          FROM chat_threads ct
          INNER JOIN user_chat_thread_memberships uctm
                  ON uctm.thread_id = ct.id
                 AND uctm.user_id = :user_id
                 AND uctm.notification_level = :watching_level
          INNER JOIN chat_messages cm
                  ON cm.thread_id = ct.id
                 AND cm.chat_channel_id = lc.chat_channel_id
          WHERE ct.channel_id = lc.chat_channel_id
            AND (lc.threading_enabled OR ct.force)
            AND cm.id != ct.original_message_id
            AND cm.user_id != :user_id
            AND cm.deleted_at IS NULL
            AND cm.id > COALESCE(uctm.last_read_message_id, 0)
            AND EXISTS (
              SELECT 1 FROM chat_messages om
              WHERE om.id = ct.original_message_id AND om.deleted_at IS NULL
            )
        ) watched_calc ON true
      SQL

      sql = <<~SQL if !include_read
        SELECT * FROM (
          #{sql}
        ) AS channel_tracking
        WHERE (unread_count > 0 OR mention_count > 0 OR watched_threads_unread_count > 0)
      SQL

      sql += <<~SQL if include_missing_memberships && include_read
        UNION ALL
        SELECT chat_channels.id AS channel_id, 0 AS unread_count, 0 AS mention_count, 0 AS watched_threads_unread_count
        FROM chat_channels
        LEFT JOIN user_chat_channel_memberships ON user_chat_channel_memberships.chat_channel_id = chat_channels.id
          AND user_chat_channel_memberships.user_id = :user_id
        WHERE chat_channels.id IN (:channel_ids) AND user_chat_channel_memberships.id IS NULL
        GROUP BY chat_channels.id
        LIMIT :limit
      SQL

      DB.query(
        sql,
        channel_ids: channel_ids,
        user_id: user.id,
        watching_level: ::Chat::UserChatThreadMembership.notification_levels[:watching],
        limit: MAX_CHANNELS,
      )
    end
  end
end
