# frozen_string_literal: true

module Chat
  class AutoJoinChannels
    include Service::Base

    ALLOWED_GROUP_PERMISSIONS = [
      CategoryGroup.permission_types[:create_post],
      CategoryGroup.permission_types[:full],
    ]
    RECENTLY_SEEN_WINDOW = 30.days

    policy :chat_enabled?

    params do
      attribute :user_id, :integer
      attribute :channel_id, :integer
      attribute :category_id, :integer
    end

    only_if(:auto_join_possible) do
      lock(:user_id, :channel_id, :category_id) do
        try(PG::UniqueViolation) { step :create_memberships }
      end
    end

    private

    def chat_enabled?
      SiteSetting.chat_enabled
    end

    def auto_join_possible(params:)
      max_users = SiteSetting.max_chat_auto_joined_users
      return false if max_users <= 0
      return false if params.user_id && params.user_id <= 0

      args = { max_users: }
      checks = []

      if params.user_id
        args[:user_id] = params.user_id
        args[:last_seen_at] = RECENTLY_SEEN_WINDOW.ago
        checks << <<~SQL
          EXISTS (
            SELECT 1
            FROM users
            WHERE id = :user_id
              AND active = TRUE
              AND staged = FALSE
              AND last_seen_at > :last_seen_at
          )
        SQL
      end

      channel_conditions = [
        "auto_join_users = TRUE",
        "chatable_type = 'Category'",
        "deleted_at IS NULL",
        "user_count < :max_users",
      ]

      if params.channel_id
        args[:channel_id] = params.channel_id
        channel_conditions << "id = :channel_id"
      end

      if params.category_id
        args[:category_id] = params.category_id
        channel_conditions << "chatable_id = :category_id"
      end

      checks << <<~SQL
        EXISTS (
          SELECT 1
          FROM chat_channels
          WHERE #{channel_conditions.join(" AND ")}
        )
      SQL

      DB.query_single("SELECT 1 WHERE #{checks.join(" AND ")}", args).any?
    end

    def create_memberships(params:)
      automatic = ::Chat::UserChatChannelMembership.join_modes[:automatic]
      group_permissions = ALLOWED_GROUP_PERMISSIONS
      group_ids = SiteSetting.chat_allowed_groups_map
      everyone_allowed =
        group_ids.include?(Group::AUTO_GROUPS[:everyone]) ||
          group_ids.include?(Group::AUTO_GROUPS[:logged_in_users])
      max_users = SiteSetting.max_chat_auto_joined_users
      now = Time.zone.now
      last_seen_at = RECENTLY_SEEN_WINDOW.ago

      # used to filter down to a specific user, chat channel, or category
      user_sql = params.user_id ? "AND u.id = #{params.user_id}" : ""
      channel_sql = params.channel_id ? "AND cc.id = #{params.channel_id}" : ""
      category_sql = params.category_id ? "AND c.id = #{params.category_id}" : ""

      sql = <<~SQL
        WITH chat_users AS ( -- users that are allowed to join chat
          SELECT u.id
            FROM users u
            JOIN user_options uo ON uo.user_id = u.id AND uo.chat_enabled = TRUE
           WHERE u.id > 0
             AND u.active = TRUE
             AND u.staged = FALSE
             AND (u.suspended_till IS NULL OR u.suspended_till <= :now)
             AND (u.silenced_till IS NULL OR u.silenced_till <= :now)
             AND NOT EXISTS (SELECT 1 FROM anonymous_users au WHERE au.user_id = u.id)
             AND u.last_seen_at > :last_seen_at
             #{user_sql}
             #{everyone_allowed ? "" : "AND EXISTS (SELECT 1 FROM group_users gu WHERE gu.user_id = u.id AND gu.group_id IN (:group_ids))"}
           ORDER BY u.last_seen_at DESC
           LIMIT :max_users
        ), valid_chat_channels AS ( -- auto joinable chat channels
          SELECT cc.id, cc.chatable_id
            FROM chat_channels cc
           WHERE cc.auto_join_users = TRUE
             AND cc.chatable_type = 'Category'
             AND cc.deleted_at IS NULL
             AND cc.user_count < :max_users
             #{channel_sql}
        ), public AS ( -- public chat channels
          SELECT cu.id AS user_id, cc.id AS chat_channel_id
            FROM valid_chat_channels cc
            CROSS JOIN chat_users cu
            JOIN categories c ON c.id = cc.chatable_id AND c.read_restricted = FALSE #{category_sql}
        ), private AS ( -- private chat channels
          SELECT DISTINCT cu.id AS user_id, cc.id AS chat_channel_id
            FROM valid_chat_channels cc
            JOIN categories c ON c.id = cc.chatable_id AND c.read_restricted = TRUE #{category_sql}
            JOIN category_groups cg ON cg.category_id = c.id AND cg.permission_type IN (:group_permissions)
            JOIN chat_users cu ON cg.group_id = :logged_in_users OR EXISTS (
              SELECT 1 FROM group_users gu WHERE gu.group_id = cg.group_id AND gu.user_id = cu.id
            )
        )
        INSERT INTO user_chat_channel_memberships (user_id, chat_channel_id, following, join_mode, created_at, updated_at)
        SELECT p.user_id, p.chat_channel_id, TRUE, :automatic, :now, :now
          FROM (
            SELECT * FROM public
            UNION ALL
            SELECT * FROM private
          ) p
          LEFT JOIN user_chat_channel_memberships uccm ON uccm.user_id = p.user_id AND uccm.chat_channel_id = p.chat_channel_id
         WHERE uccm.user_id IS NULL
        RETURNING chat_channel_id, user_id
      SQL

      channel_to_users = Hash.new { |h, k| h[k] = [] }
      args = {
        now:,
        last_seen_at:,
        group_ids:,
        max_users:,
        group_permissions:,
        automatic:,
        logged_in_users: Group::AUTO_GROUPS[:logged_in_users],
      }

      DB
        .query_array(sql, args)
        .each { |channel_id, user_id| channel_to_users[channel_id] << user_id }

      ::Chat::Channel
        .where(id: channel_to_users.keys)
        .find_each do |channel|
          ::Chat::ChannelMembershipManager.new(channel).recalculate_user_count
          ::Chat::Publisher.publish_new_channel(channel, channel_to_users[channel.id])
        end
    end
  end
end
