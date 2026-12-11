# frozen_string_literal: true

module DiscourseMcp
  module Tools
    class ListPrivateMessages
      REQUIRED_SCOPES = [Scopes::PRIVATE_MESSAGES_READ].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: [],
          username: SchemaDefinition.string(min_length: 1, max_length: 60),
          mailbox:
            SchemaDefinition.string(enum: PrivateMessageReadQuery::MAILBOXES, default: "inbox"),
          group_name: SchemaDefinition.string(min_length: 1, max_length: 100),
          page: SchemaDefinition.integer(minimum: 0, default: 0),
          per_page: SchemaDefinition.integer(minimum: 1, maximum: 100, default: 30),
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          mailbox: SchemaDefinition.string,
          username: SchemaDefinition.string,
          group_name: SchemaDefinition.string(nullable: true),
          messages: SchemaDefinition.array(items: SchemaDefinition::OBJECT),
          meta: SchemaDefinition::OBJECT,
        )

      def self.call(arguments:, request_context:)
        mailbox = arguments.fetch("mailbox", "inbox")
        page = arguments.fetch("page", 0)
        per_page = arguments.fetch("per_page", 30)
        guardian = request_context.guardian
        list =
          PrivateMessageReadQuery.new(guardian:).list(
            username: arguments["username"],
            mailbox:,
            group_name: arguments["group_name"],
            page:,
            per_page:,
          )
        target = list.target

        ToolHelpers.text_and_structured(
          mailbox:,
          username: target.username,
          group_name: list.group&.name,
          messages:
            list.topics.map do |topic|
              message_json(
                topic,
                target,
                guardian,
                list.topic_users[topic.id],
                list.archived.fetch(topic.id, false),
              )
            end,
          meta: {
            page:,
            per_page:,
            has_more: list.has_more,
          },
        )
      rescue PrivateMessageReadQuery::SentGroupMailbox
        raise ToolError, I18n.t("mcp.errors.group_mailbox_sent")
      rescue PrivateMessageReadQuery::GroupNotFound
        raise ToolError, I18n.t("mcp.errors.group_not_found")
      end

      def self.message_json(topic, target, guardian, topic_user, message_archived)
        seen =
          topic_user&.last_read_post_number.present? || topic.dismissed ||
            topic.created_at < target.user_option.treat_as_new_topic_start_date
        {
          topic_id: topic.id,
          slug: topic.slug,
          title: topic.title,
          posts_count: topic.posts_count,
          reply_count: topic.reply_count,
          created_at: topic.created_at.iso8601,
          last_posted_at: topic.last_posted_at&.iso8601,
          bumped_at: topic.bumped_at&.iso8601,
          last_read_post_number: topic_user&.last_read_post_number,
          unread_posts: topic_user ? Unread.new(topic, topic_user, guardian).unread_posts : 0,
          unseen: !seen,
          topic_archived: topic.archived,
          message_archived:,
          notification_level: topic_user&.notification_level,
          recent_participants:
            Array(topic.participants).map do |poster|
              {
                user_id: poster.user&.id,
                username: poster.user&.username,
                name: SiteSetting.enable_names? ? poster.user&.name : nil,
              }
            end,
        }
      end
      private_class_method :message_json
    end

    class ReadPrivateMessage
      REQUIRED_SCOPES = [Scopes::PRIVATE_MESSAGES_READ].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[topic_id],
          topic_id: SchemaDefinition.integer(minimum: 1),
          post_limit: SchemaDefinition.integer(minimum: 1, maximum: 50, default: 5),
          start_post_number: SchemaDefinition.integer(minimum: 1),
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          topic_id: SchemaDefinition.integer,
          slug: SchemaDefinition.string,
          title: SchemaDefinition.string,
          archetype: SchemaDefinition.string,
          subtype: SchemaDefinition.string(nullable: true),
          posts_count: SchemaDefinition.integer,
          last_read_post_number: SchemaDefinition.integer(nullable: true),
          topic_archived: SchemaDefinition::BOOLEAN,
          message_archived: SchemaDefinition::BOOLEAN,
          allowed_users: SchemaDefinition.array(items: SchemaDefinition::OBJECT),
          allowed_groups: SchemaDefinition.array(items: SchemaDefinition::OBJECT),
          posts: SchemaDefinition.array(items: SchemaDefinition::OBJECT),
          meta: SchemaDefinition::OBJECT,
        )

      def self.call(arguments:, request_context:)
        start_post_number = arguments.fetch("start_post_number", 1)
        result =
          PrivateMessageReadQuery.new(guardian: request_context.guardian).read(
            topic_id: arguments.fetch("topic_id"),
            start_post_number:,
            post_limit: arguments.fetch("post_limit", 5),
          )
        topic = result.topic

        ToolHelpers.text_and_structured(
          topic_id: topic.id,
          slug: topic.slug,
          title: topic.title,
          archetype: topic.archetype,
          subtype: topic.subtype,
          posts_count: topic.posts_count,
          last_read_post_number: result.topic_user&.last_read_post_number,
          topic_archived: topic.archived,
          message_archived: result.message_archived,
          allowed_users: topic.allowed_users.map { |user| user_json(user) },
          allowed_groups: topic.allowed_groups.map { |group| group_json(group) },
          posts:
            result.posts.map { |post| ToolHelpers.evidence_post_json(post, include_raw: true) },
          meta: {
            start_post: start_post_number,
            returned: result.posts.length,
            has_more: result.has_more,
          },
        )
      rescue PrivateMessageReadQuery::MessageNotFound
        raise ToolError, I18n.t("mcp.errors.private_message_not_found")
      end

      def self.private_message_topic!(topic_id, guardian)
        PrivateMessageReadQuery.new(guardian:).find(topic_id:)
      rescue PrivateMessageReadQuery::MessageNotFound
        raise ToolError, I18n.t("mcp.errors.private_message_not_found")
      end

      def self.user_json(user)
        { id: user.id, username: user.username, name: SiteSetting.enable_names? ? user.name : nil }
      end

      def self.group_json(group)
        { id: group.id, name: group.name, full_name: group.full_name }
      end
    end

    class CreatePrivateMessage
      REQUIRED_SCOPES = [Scopes::PRIVATE_MESSAGES_WRITE].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[title raw],
          title: SchemaDefinition.string(min_length: 1, max_length: 300),
          raw: SchemaDefinition.string(min_length: 1, max_length: 30_000),
          usernames:
            SchemaDefinition.array(
              items: SchemaDefinition.string(min_length: 1, max_length: 60),
              max_items: 100,
            ),
          group_names:
            SchemaDefinition.array(
              items: SchemaDefinition.string(min_length: 1, max_length: 100),
              max_items: 100,
            ),
          email_addresses:
            SchemaDefinition.array(items: SchemaDefinition.string(format: "email"), max_items: 100),
          author_username: SchemaDefinition.string(min_length: 1, max_length: 60),
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          id: SchemaDefinition.integer,
          topic_id: SchemaDefinition.integer,
          post_number: SchemaDefinition.integer,
          slug: SchemaDefinition.string,
          title: SchemaDefinition.string,
        )

      def self.call(arguments:, request_context:)
        ToolHelpers.ensure_current_author!(arguments, request_context.user)
        post =
          PrivateMessageActions.create!(
            guardian: request_context.guardian,
            title: arguments.fetch("title"),
            raw: arguments.fetch("raw"),
            usernames: Array(arguments["usernames"]),
            group_names: Array(arguments["group_names"]),
            email_addresses: Array(arguments["email_addresses"]),
          )
        ToolHelpers.text_and_structured(
          id: post.id,
          topic_id: post.topic_id,
          post_number: post.post_number,
          slug: post.topic.slug,
          title: post.topic.title,
        )
      rescue PrivateMessageActions::Error => error
        raise ToolError, I18n.t(error.translation_key, **error.details)
      end
    end

    class ReplyPrivateMessage
      REQUIRED_SCOPES = [Scopes::PRIVATE_MESSAGES_WRITE].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[topic_id raw],
          topic_id: SchemaDefinition.integer(minimum: 1),
          raw: SchemaDefinition.string(min_length: 1, max_length: 30_000),
          reply_to_post_number: SchemaDefinition.integer(minimum: 1),
          author_username: SchemaDefinition.string(min_length: 1, max_length: 60),
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          id: SchemaDefinition.integer,
          topic_id: SchemaDefinition.integer,
          post_number: SchemaDefinition.integer,
          reply_to_post_number: SchemaDefinition.integer(nullable: true),
          slug: SchemaDefinition.string,
        )

      def self.call(arguments:, request_context:)
        ToolHelpers.ensure_current_author!(arguments, request_context.user)
        topic =
          ReadPrivateMessage.private_message_topic!(
            arguments.fetch("topic_id"),
            request_context.guardian,
          )
        post =
          PrivateMessageActions.reply!(
            guardian: request_context.guardian,
            topic:,
            raw: arguments.fetch("raw"),
            reply_to_post_number: arguments["reply_to_post_number"],
          )
        ToolHelpers.text_and_structured(
          id: post.id,
          topic_id: post.topic_id,
          post_number: post.post_number,
          reply_to_post_number: post.reply_to_post_number,
          slug: topic.slug,
        )
      end
    end

    class InviteToPrivateMessage
      REQUIRED_SCOPES = [Scopes::PRIVATE_MESSAGES_WRITE].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[topic_id],
          topic_id: SchemaDefinition.integer(minimum: 1),
          username: SchemaDefinition.string(min_length: 1, max_length: 60),
          group_name: SchemaDefinition.string(min_length: 1, max_length: 100),
          email_address: SchemaDefinition.string(format: "email"),
          notify_group_members: SchemaDefinition::BOOLEAN,
          custom_message: SchemaDefinition.string(min_length: 1, max_length: 3_000),
          author_username: SchemaDefinition.string(min_length: 1, max_length: 60),
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          optional: %w[group notifications_requested user participant_added outcome_confirmed],
          topic_id: SchemaDefinition.integer,
          recipient_type: SchemaDefinition.string,
          status: SchemaDefinition.string,
          group: SchemaDefinition::OBJECT,
          notifications_requested: SchemaDefinition::BOOLEAN,
          user: SchemaDefinition::OBJECT,
          participant_added: SchemaDefinition::BOOLEAN,
          outcome_confirmed: SchemaDefinition::BOOLEAN,
        )

      def self.call(arguments:, request_context:)
        ToolHelpers.ensure_current_author!(arguments, request_context.user)
        topic =
          ReadPrivateMessage.private_message_topic!(
            arguments.fetch("topic_id"),
            request_context.guardian,
          )
        result =
          PrivateMessageActions.invite!(
            guardian: request_context.guardian,
            topic:,
            username: arguments["username"],
            group_name: arguments["group_name"],
            email_address: arguments["email_address"],
            notify_group_members: arguments["notify_group_members"],
            custom_message: arguments["custom_message"],
          )
        ToolHelpers.text_and_structured(topic_id: topic.id, **invitation_json(result))
      rescue PrivateMessageActions::Error => error
        raise ToolError, I18n.t(error.translation_key, **error.details)
      end

      def self.invitation_json(result)
        case result.type
        when :group
          {
            recipient_type: "group",
            status: "added",
            group: ReadPrivateMessage.group_json(result.recipient),
            notifications_requested: result.notifications_requested,
          }
        when :user
          {
            recipient_type: "user",
            status: "added",
            user: ReadPrivateMessage.user_json(result.recipient),
          }
        when :email
          {
            recipient_type: "email",
            status: "submitted",
            participant_added: false,
            outcome_confirmed: false,
          }
        end
      end
      private_class_method :invitation_json
    end
  end
end
