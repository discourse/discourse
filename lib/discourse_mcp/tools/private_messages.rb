# frozen_string_literal: true

module DiscourseMcp
  module Tools
    class ListPrivateMessages
      REQUIRED_SCOPES = [Scopes::PRIVATE_MESSAGES_READ].freeze
      MAILBOXES = %w[inbox sent archive unread new].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: [],
          username: SchemaDefinition.string(min_length: 1, max_length: 60),
          mailbox: SchemaDefinition.string(enum: MAILBOXES, default: "inbox"),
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
        ToolHelpers.text_and_structured(
          list!(arguments, user: request_context.user, guardian: request_context.guardian),
        )
      end

      # members_only keeps to the user's own mailbox and groups they belong to, even
      # for an admin who can open any mailbox
      def self.list!(arguments, user:, guardian:, members_only: false)
        mailbox = arguments.fetch("mailbox", "inbox")
        page = arguments.fetch("page", 0)
        per_page = arguments.fetch("per_page", 30)
        target = User.find_by_username(arguments["username"] || user.username)
        if target.blank? || !guardian.can_see_private_messages?(target.id) ||
             ((members_only || %w[unread new].include?(mailbox)) && target.id != user.id)
          raise Discourse::InvalidAccess
        end

        group = group_for(arguments["group_name"], mailbox, guardian, member: members_only && user)
        list = message_list(target, mailbox, group, page, per_page, guardian)
        topics = list.topics
        lookahead_page = (page + 1) * per_page
        has_more = message_list(target, mailbox, group, lookahead_page, 1, guardian).topics.present?
        preload_participants(topics, target)
        archive_state = archive_state(topics, target)
        topic_users =
          TopicUser.where(user_id: target.id, topic_id: topics.map(&:id)).index_by(&:topic_id)

        {
          mailbox:,
          username: target.username,
          group_name: group&.name,
          messages:
            topics.map do |topic|
              message_json(
                topic,
                target,
                guardian,
                topic_users[topic.id],
                archive_state.fetch(topic.id, false),
              )
            end,
          meta: {
            page:,
            per_page:,
            has_more:,
          },
        }
      end

      def self.group_for(group_name, mailbox, guardian, member: nil)
        return if group_name.blank?
        raise ToolError, I18n.t("mcp.errors.group_mailbox_sent") if mailbox == "sent"

        group = Group.find_by("LOWER(name) = ?", group_name.downcase)
        if member
          # one answer for a missing group and a group the member is not in, so a
          # hidden group's name stays hidden
          if group.blank? || !GroupUser.exists?(group_id: group.id, user_id: member.id)
            raise Discourse::InvalidAccess
          end
        end
        raise ToolError, I18n.t("mcp.errors.group_not_found") if group.blank?
        raise Discourse::InvalidAccess if !guardian.can_see_group_messages?(group)
        group
      end
      private_class_method :group_for

      def self.message_list(target, mailbox, group, page, per_page, guardian)
        query = TopicQuery.new(target, page:, per_page:, group_name: group&.name, guardian:)
        method_name = "list_private_messages"
        method_name += "_group" if group
        method_name += "_#{mailbox}" if mailbox != "inbox"
        query.public_send(method_name, target)
      end
      private_class_method :message_list

      def self.preload_participants(topics, target)
        user_ids = topics.flat_map(&:allowed_user_ids)
        user_lookup = UserLookup.new(user_ids)
        topics.each do |topic|
          topic.participants = topic.participants_summary(user: target, user_lookup:)
        end
      end
      private_class_method :preload_participants

      def self.archive_state(topics, target)
        topic_ids = topics.map(&:id)
        user_archived_ids =
          UserArchivedMessage.where(user_id: target.id, topic_id: topic_ids).pluck(:topic_id).to_set
        group_ids = topics.flat_map(&:allowed_group_ids).uniq
        member_group_ids = GroupUser.where(user_id: target.id, group_id: group_ids).pluck(:group_id)
        archived_pairs =
          GroupArchivedMessage
            .where(topic_id: topic_ids, group_id: member_group_ids)
            .pluck(:topic_id, :group_id)
            .to_set

        topics.to_h do |topic|
          topic_group_ids = topic.allowed_group_ids & member_group_ids
          all_groups_archived =
            topic_group_ids.present? &&
              topic_group_ids.all? { |group_id| archived_pairs.include?([topic.id, group_id]) }
          [topic.id, user_archived_ids.include?(topic.id) || all_groups_archived]
        end
      end
      private_class_method :archive_state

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
        ToolHelpers.text_and_structured(
          read!(arguments, user: request_context.user, guardian: request_context.guardian),
        )
      end

      # members_only reads only PMs the user takes part in, even for an admin who can
      # open any PM
      def self.read!(arguments, user:, guardian:, members_only: false)
        topic =
          private_message_topic!(
            arguments.fetch("topic_id"),
            guardian,
            member: members_only && user,
          )
        start_post_number = arguments.fetch("start_post_number", 1)
        post_limit = arguments.fetch("post_limit", 5)
        posts =
          Post
            .secured(guardian)
            .where(topic_id: topic.id, post_number: start_post_number..)
            .order(:post_number)
            .includes(:topic, :user)
            .limit(post_limit + 1)
            .to_a
        has_more = posts.length > post_limit
        posts = posts.first(post_limit)
        topic_user = TopicUser.find_by(topic:, user:)

        {
          topic_id: topic.id,
          slug: topic.slug,
          title: topic.title,
          archetype: topic.archetype,
          subtype: topic.subtype,
          posts_count: topic.posts_count,
          last_read_post_number: topic_user&.last_read_post_number,
          topic_archived: topic.archived,
          message_archived: topic.message_archived?(user),
          allowed_users: topic.allowed_users.map { |allowed| user_json(allowed) },
          allowed_groups: topic.allowed_groups.map { |group| group_json(group) },
          posts: posts.map { |post| ToolHelpers.evidence_post_json(post, include_raw: true) },
          meta: {
            start_post: start_post_number,
            returned: posts.length,
            has_more:,
          },
        }
      end

      # member: a user who must take part in the PM, directly or through a group
      def self.private_message_topic!(topic_id, guardian, member: nil)
        topic = Topic.includes(:allowed_users, :allowed_groups).find_by(id: topic_id)
        if topic.blank? || !topic.private_message? || !guardian.can_see?(topic) ||
             (member && !participant?(topic, member))
          raise ToolError, I18n.t("mcp.errors.private_message_not_found")
        end
        topic
      end

      def self.participant?(topic, user)
        topic.allowed_users.any? { |allowed| allowed.id == user.id } ||
          topic.allowed_group_users.exists?(id: user.id)
      end
      private_class_method :participant?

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
        ToolHelpers.text_and_structured(create!(arguments, guardian: request_context.guardian))
      end

      def self.create!(arguments, guardian:, custom_fields: nil)
        user = guardian.user or raise Discourse::InvalidAccess
        ToolHelpers.ensure_current_author!(arguments, user)
        usernames = Array(arguments["usernames"])
        group_names = Array(arguments["group_names"])
        emails = Array(arguments["email_addresses"])
        if usernames.empty? && group_names.empty? && emails.empty?
          raise ToolError, I18n.t("mcp.errors.private_message_recipient_required")
        end
        ensure_recipient_limit!(user, usernames, group_names, emails)

        options = {
          title: arguments.fetch("title"),
          raw: arguments.fetch("raw"),
          archetype: Archetype.private_message,
        }
        options[:custom_fields] = custom_fields if custom_fields.present?
        options[:target_usernames] = usernames.uniq(&:downcase).join(",") if usernames.present?
        options[:target_group_names] = group_names.uniq(&:downcase).join(
          ",",
        ) if group_names.present?
        options[:target_emails] = emails.uniq(&:downcase).join(",") if emails.present?
        post = PostCreator.create!(user, options)
        {
          id: post.id,
          topic_id: post.topic_id,
          post_number: post.post_number,
          slug: post.topic.slug,
          title: post.topic.title,
        }
      end

      def self.ensure_recipient_limit!(user, usernames, group_names, emails)
        return if user.staff?

        recipient_count =
          [usernames, group_names, emails].sum do |recipients|
            recipients
              .flat_map { |recipient| recipient.to_s.split(",") }
              .map(&:strip)
              .reject(&:empty?)
              .uniq(&:downcase)
              .length
          end
        return if recipient_count <= SiteSetting.max_allowed_message_recipients

        raise ToolError,
              I18n.t(
                :max_pm_recipients,
                recipients_limit: SiteSetting.max_allowed_message_recipients,
              )
      end
      private_class_method :ensure_recipient_limit!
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
        ToolHelpers.text_and_structured(reply!(arguments, guardian: request_context.guardian))
      end

      def self.reply!(arguments, guardian:, members_only: false, custom_fields: nil)
        user = guardian.user or raise Discourse::InvalidAccess
        ToolHelpers.ensure_current_author!(arguments, user)
        topic =
          ReadPrivateMessage.private_message_topic!(
            arguments.fetch("topic_id"),
            guardian,
            member: (user if members_only),
          )
        options = {
          topic_id: topic.id,
          raw: arguments.fetch("raw"),
          reply_to_post_number: arguments["reply_to_post_number"],
        }
        options[:custom_fields] = custom_fields if custom_fields.present?
        post = PostCreator.create!(user, options)
        {
          id: post.id,
          topic_id: post.topic_id,
          post_number: post.post_number,
          reply_to_post_number: post.reply_to_post_number,
          slug: topic.slug,
        }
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
        ToolHelpers.text_and_structured(invite!(arguments, guardian: request_context.guardian))
      end

      def self.invite!(arguments, guardian:, members_only: false)
        user = guardian.user or raise Discourse::InvalidAccess
        ToolHelpers.ensure_current_author!(arguments, user)
        topic =
          ReadPrivateMessage.private_message_topic!(
            arguments.fetch("topic_id"),
            guardian,
            member: (user if members_only),
          )
        recipients = arguments.values_at("username", "group_name", "email_address").compact_blank
        if recipients.length != 1
          raise ToolError, I18n.t("mcp.errors.private_message_single_recipient")
        end
        if arguments.key?("notify_group_members") && arguments["group_name"].blank?
          raise ToolError, I18n.t("mcp.errors.private_message_group_notification")
        end
        if arguments["custom_message"].present? && arguments["email_address"].blank?
          raise ToolError, I18n.t("mcp.errors.private_message_email_message")
        end
        ensure_recipient_slot!(topic, guardian)

        if arguments["group_name"].present?
          invite_group!(topic, arguments, user, guardian)
        elsif arguments["username"].present?
          invite_user!(topic, arguments.fetch("username"), user, guardian)
        else
          invite_email!(topic, arguments, user, guardian)
        end
      end

      def self.invite_group!(topic, arguments, actor, guardian)
        group = Group.find_by(name: arguments.fetch("group_name"))
        raise ToolError, I18n.t("mcp.errors.group_not_found") if group.blank?
        guardian.ensure_can_invite_group_to_private_message!(group, topic)

        notifications_requested = arguments.fetch("notify_group_members", true)
        topic.invite_group(actor, group, should_notify: notifications_requested)
        {
          topic_id: topic.id,
          recipient_type: "group",
          status: "added",
          group: ReadPrivateMessage.group_json(group),
          notifications_requested:,
        }
      end
      private_class_method :invite_group!

      def self.ensure_recipient_slot!(topic, guardian)
        return if guardian.is_staff? || !topic.reached_recipients_limit?

        raise ToolError,
              I18n.t(
                "pm_reached_recipients_limit",
                recipients_limit: SiteSetting.max_allowed_message_recipients,
              )
      end
      private_class_method :ensure_recipient_slot!

      def self.invite_user!(topic, username, actor, guardian)
        user = User.find_by_username(username)
        raise ToolError, I18n.t("mcp.errors.user_not_found") if user.blank?
        raise Discourse::InvalidAccess if !guardian.can_invite_to?(topic)

        added = topic.invite(actor, user.username)
        raise ToolError, I18n.t("mcp.errors.private_message_invite_failed") if !added
        {
          topic_id: topic.id,
          recipient_type: "user",
          status: "added",
          user: ReadPrivateMessage.user_json(user),
        }
      end
      private_class_method :invite_user!

      def self.invite_email!(topic, arguments, actor, guardian)
        raise Discourse::InvalidAccess if !guardian.can_invite_via_email?(topic)

        email_address = arguments.fetch("email_address")
        if User.find_by_email(email_address)
          return(
            {
              topic_id: topic.id,
              recipient_type: "email",
              status: "submitted",
              participant_added: false,
              outcome_confirmed: false,
            }
          )
        end

        added = topic.invite(actor, email_address, nil, arguments["custom_message"])
        raise ToolError, I18n.t("mcp.errors.private_message_invite_failed") if !added
        {
          topic_id: topic.id,
          recipient_type: "email",
          status: "submitted",
          participant_added: false,
          outcome_confirmed: false,
        }
      end
      private_class_method :invite_email!
    end
  end
end
