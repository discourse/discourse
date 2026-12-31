# frozen_string_literal: true

module Chat
  # Queries messages for a specific channel. This can be used in two modes:
  #
  # 1. Query messages around a target_message_id or target_date. This is used
  #    when a user needs to jump to the middle of a messages stream or load
  #    around a target. There is no pagination or direction
  #    here, just a limit on past and future messages.
  # 2. Query messages with paginations and direction. This is used for normal
  #    scrolling of the messages stream of a channel.
  #
  # In both scenarios a thread_id can be provided to only get messages related
  # to that thread within the channel.
  #
  # It is assumed that the user's permission to view the channel has already been
  # established by the caller.
  class MessagesQuery
    PAST_MESSAGE_LIMIT = 25
    FUTURE_MESSAGE_LIMIT = 25
    PAST = "past"
    FUTURE = "future"
    VALID_DIRECTIONS = [PAST, FUTURE]
    MAX_PAGE_SIZE = 500

    # @param channel [Chat::Channel] The channel to query messages within.
    # @param guardian [Guardian] The guardian to use for permission checks.
    # @param thread_id [Integer] (optional) The thread ID to filter messages by.
    # @param target_message_id [Integer] (optional) The message ID to query around.
    #   It is assumed that the caller already checked if this exists.
    # @param target_date [String] (optional) The date to query around.
    # @param include_thread_messages [Boolean] (optional) Whether to include messages
    #   that are linked to a thread.
    # @param page_size [Integer] (optional) The number of messages to fetch when not
    #   using the target_message_id param.
    # @param direction [String] (optional) The direction to fetch messages in when not
    #   using the target_message_id param. Must be valid. If not provided, only the
    #   latest messages for the channel are loaded.
    # @param include_target_message_id [Boolean] (optional) Specifies whether the target message specified by
    #   target_message_id should be included in the results. This parameter modifies the behavior when querying messages:
    #   - When true and the direction is set to "past", the query will include messages up to and including the target message.
    #   - When true and the direction is set to "future", the query will include messages starting from and including the target message.
    #   - When false, the query will exclude the target message, fetching only those messages strictly before or after it, depending on the direction.

    def self.call(
      channel:,
      guardian:,
      thread_id: nil,
      target_message_id: nil,
      include_thread_messages: false,
      page_size: PAST_MESSAGE_LIMIT + FUTURE_MESSAGE_LIMIT,
      direction: nil,
      target_date: nil,
      include_target_message_id: false
    )
      include_bookmarks = guardian.user.present?
      messages = base_query(channel: channel, include_bookmarks: include_bookmarks)
      messages = messages.with_deleted if guardian.can_moderate_chat?(channel.chatable)
      if thread_id.present?
        include_thread_messages = true
        messages = messages.where(thread_id: thread_id)
      end

      if include_thread_messages
        if !thread_id.present?
          messages =
            messages.left_joins(:thread).where(
              "chat_threads.id IS NULL OR chat_threads.force = false OR
                chat_messages.broadcasted OR chat_messages.id = chat_threads.original_message_id",
            )
        end
      else
        messages = messages.channel_stream
      end

      result =
        if target_message_id.present? && direction.blank?
          query_around_target(
            target_message_id,
            channel,
            messages,
            include_bookmarks: include_bookmarks,
          )
        else
          if target_date.present?
            query_by_date(target_date, channel, messages)
          else
            query_paginated_messages(
              direction,
              page_size,
              channel,
              messages,
              target_message_id: target_message_id,
              include_target_message_id: include_target_message_id,
            )
          end
        end

      if guardian.can_moderate_chat?(channel.chatable)
        preload_moderator_in_reply_to(result, channel)
      end
      result
    end

    def self.base_query(channel:, include_bookmarks: true)
      query =
        Chat::Message
          .includes(in_reply_to: [:user, chat_webhook_event: [:incoming_chat_webhook]])
          .includes(:revisions)
          .includes(user: %i[flair_group primary_group])
          .includes(chat_webhook_event: :incoming_chat_webhook)
          .includes(reactions: :user)
          .includes(uploads: { optimized_videos: :optimized_upload })
          .includes(chat_channel: :chatable)
          .includes(:pinned_message)
          .where(chat_channel_id: channel.id)

      query = query.includes(:bookmarks) if include_bookmarks

      user_includes = SiteSetting.enable_user_status ? %i[user_status user_option] : %i[user_option]
      query.includes(
        user: user_includes,
        user_mentions: {
          user: user_includes,
        },
        thread: {
          original_message: [{ user: user_includes }, { user_mentions: { user: user_includes } }],
          last_message: [:uploads, { user: user_includes }],
        },
      )
    end

    def self.query_around_target(target_message_id, channel, messages, include_bookmarks: true)
      target_message =
        base_query(channel: channel, include_bookmarks: include_bookmarks).with_deleted.find_by(
          id: target_message_id,
        )

      past_messages, can_load_more_past =
        fetch_page(
          messages.where(
            "(chat_messages.created_at, chat_messages.id) < (?, ?)",
            target_message.created_at,
            target_message.id,
          ).order(created_at: :desc, id: :desc),
          PAST_MESSAGE_LIMIT,
        )

      future_messages, can_load_more_future =
        fetch_page(
          messages.where(
            "(chat_messages.created_at, chat_messages.id) > (?, ?)",
            target_message.created_at,
            target_message.id,
          ).order(created_at: :asc, id: :asc),
          FUTURE_MESSAGE_LIMIT,
        )

      {
        past_messages: past_messages,
        future_messages: future_messages,
        target_message: target_message,
        can_load_more_past: can_load_more_past,
        can_load_more_future: can_load_more_future,
      }
    end

    def self.query_paginated_messages(
      direction,
      page_size,
      channel,
      messages,
      target_message_id: nil,
      include_target_message_id: false
    )
      page_size = [page_size || MAX_PAGE_SIZE, MAX_PAGE_SIZE].min

      if target_message_id.present?
        condition = nil

        if include_target_message_id
          condition = direction == PAST ? "<=" : ">="
        else
          condition = direction == PAST ? "<" : ">"
        end

        messages = messages.where(<<~SQL, target_message_id: target_message_id.to_i)
          (chat_messages.created_at, chat_messages.id) #{condition}
          (SELECT created_at, id FROM chat_messages WHERE id = :target_message_id)
        SQL
      end

      order = direction == FUTURE ? "ASC" : "DESC"

      messages, has_more =
        fetch_page(
          messages.order("chat_messages.created_at #{order}, chat_messages.id #{order}"),
          page_size,
        )

      if direction == FUTURE
        can_load_more_future = has_more
      elsif direction == PAST
        can_load_more_past = has_more
      else
        # When direction is blank, we'll return the latest messages.
        can_load_more_future = false
        can_load_more_past = has_more
      end

      {
        messages: direction == FUTURE ? messages : messages.reverse,
        can_load_more_past: can_load_more_past,
        can_load_more_future: can_load_more_future,
      }
    end

    def self.query_by_date(target_date, channel, messages)
      past_messages, can_load_more_past =
        fetch_page(
          messages.where("chat_messages.created_at <= ?", target_date.to_time.utc).order(
            created_at: :desc,
            id: :desc,
          ),
          PAST_MESSAGE_LIMIT,
        )

      future_messages, can_load_more_future =
        fetch_page(
          messages.where("chat_messages.created_at > ?", target_date.to_time.utc).order(
            created_at: :asc,
            id: :asc,
          ),
          FUTURE_MESSAGE_LIMIT,
        )

      {
        target_message_id: future_messages.first&.id,
        past_messages: past_messages,
        future_messages: future_messages,
        target_date: target_date,
        can_load_more_past: can_load_more_past,
        can_load_more_future: can_load_more_future,
      }
    end

    # A page that is exactly full doesn't mean more follow, so look one row past it.
    def self.fetch_page(scope, limit)
      rows = scope.limit(limit + 1).to_a
      [rows.first(limit), rows.size > limit]
    end
    private_class_method :fetch_page

    def self.preload_moderator_in_reply_to(result, channel)
      loaded_messages = [
        result[:messages],
        result[:past_messages],
        result[:target_message],
        result[:future_messages],
      ].flatten.compact
      missing_messages =
        loaded_messages.select { |m| m.in_reply_to_id.present? && m.in_reply_to.nil? }
      return if missing_messages.empty?

      in_reply_tos_by_id =
        Chat::Message
          .with_deleted_threads
          .where(chat_channel_id: channel.id, id: missing_messages.map(&:in_reply_to_id).uniq)
          .includes(:user, chat_webhook_event: [:incoming_chat_webhook])
          .index_by(&:id)

      missing_messages.each do |message|
        in_reply_to = in_reply_tos_by_id[message.in_reply_to_id]
        message.association(:in_reply_to).target = in_reply_to if in_reply_to
      end
    end
    private_class_method :preload_moderator_in_reply_to
  end
end
