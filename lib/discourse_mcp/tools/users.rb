# frozen_string_literal: true

require "directory_items_query"

module DiscourseMcp
  module Tools
    class CurrentUser
      REQUIRED_SCOPES = [DiscourseMcp::INITIAL_SCOPE].freeze
      INPUT_SCHEMA = SchemaDefinition::EMPTY_INPUT
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          id: SchemaDefinition.integer,
          username: SchemaDefinition.string,
          name: SchemaDefinition.string(nullable: true),
          trust_level: SchemaDefinition.integer,
          admin: SchemaDefinition::BOOLEAN,
          moderator: SchemaDefinition::BOOLEAN,
          scopes: SchemaDefinition.array(items: SchemaDefinition.string),
          resource: SchemaDefinition.string,
        )

      def self.call(arguments:, request_context:)
        ToolHelpers.text_and_structured(
          read!(user: request_context.user).merge(
            scopes: request_context.scopes.to_a.sort,
            resource: DiscourseMcp.resource_url,
          ),
        )
      end

      def self.read!(user:)
        raise Discourse::InvalidAccess if user.blank?
        {
          id: user.id,
          username: user.username,
          name: user.name,
          trust_level: user.trust_level,
          admin: user.admin,
          moderator: user.moderator,
        }
      end
    end

    class ListUsers
      REQUIRED_SCOPES = [Scopes::USERS_READ].freeze
      QUERIES = %w[active new staff suspended silenced pending staged].freeze
      ORDERS = %w[created last_emailed seen username trust_level days_visited posts].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: [],
          query: SchemaDefinition.string(enum: QUERIES, default: "active"),
          filter: SchemaDefinition.string(min_length: 1, max_length: 500),
          order: SchemaDefinition.string(enum: ORDERS),
          ascending: {
            type: "boolean",
            default: false,
          },
          include_emails: {
            type: "boolean",
            default: false,
          },
          page: SchemaDefinition.integer(minimum: 0, default: 0),
          limit: SchemaDefinition.integer(minimum: 1, maximum: 100, default: 100),
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          users: SchemaDefinition.array(items: SchemaDefinition::OBJECT),
          meta: SchemaDefinition::OBJECT,
        )

      def self.call(arguments:, request_context:)
        ToolHelpers.text_and_structured(list!(arguments, guardian: request_context.guardian))
      end

      def self.list!(arguments, guardian:, log_context: "MCP user listing")
        raise Discourse::InvalidAccess if !guardian.is_staff?

        page = arguments.fetch("page", 0)
        limit = arguments.fetch("limit", 100)
        include_emails = arguments.fetch("include_emails", false) && guardian.can_check_emails?(nil)
        query =
          AdminUserIndexQuery.new(
            {
              query: arguments.fetch("query", "active"),
              filter: arguments["filter"],
              order: arguments["order"],
              asc: arguments.fetch("ascending", false),
              show_emails: include_emails ? "true" : nil,
            },
            guardian:,
          )
        users_query = query.find_users_query
        users_query = users_query.preload(:primary_email) if include_emails
        users = users_query.offset(page * limit).limit(limit + 1).to_a
        has_more = users.length > limit
        users = users.first(limit)

        if include_emails
          StaffActionLogger.new(guardian.user).log_show_emails(users, context: log_context)
        end

        rows = users.map { |user| user_json(user, guardian, include_emails:) }
        {
          users: rows,
          meta: {
            page:,
            limit:,
            returned: rows.length,
            has_more:,
            next_page: has_more ? page + 1 : nil,
          },
        }
      end

      def self.user_json(user, guardian, include_emails:)
        {
          id: user.id,
          username: user.username,
          name: (SiteSetting.enable_names? || guardian.is_admin?) ? user.name : nil,
          email: include_emails && guardian.can_check_emails?(user) ? user.email : nil,
          avatar_template: user.avatar_template,
          trust_level: user.trust_level,
          created_at: user.created_at.iso8601,
          last_seen_at: user.last_seen_at&.iso8601,
          active: user.active?,
          approved: user.approved?,
          admin: user.admin?,
          moderator: user.moderator?,
          suspended: user.suspended?,
          silenced: user.silenced?,
          staged: user.staged?,
        }
      end
      private_class_method :user_json
    end

    class CreateUser
      REQUIRED_SCOPES = [Scopes::USERS_WRITE].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[username email name password],
          username: SchemaDefinition.string(min_length: 1, max_length: 60),
          email: SchemaDefinition.string(format: "email", max_length: 508),
          name: SchemaDefinition.string(min_length: 1, max_length: 255),
          password: SchemaDefinition.string(min_length: 1, max_length: 200),
          invite_code: SchemaDefinition.string(max_length: 1000),
          user_fields: {
            type: "object",
            additionalProperties: false,
            patternProperties: {
              "^[1-9][0-9]*$" => {
                oneOf: [
                  SchemaDefinition.string(max_length: 2048),
                  SchemaDefinition.array(
                    items: SchemaDefinition.string(max_length: 2048),
                    max_items: 2048,
                  ),
                ],
              },
            },
          },
          active: {
            type: "boolean",
            default: true,
          },
          approved: {
            type: "boolean",
            default: true,
          },
          upload_id: SchemaDefinition.integer(minimum: 1),
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          created: SchemaDefinition::BOOLEAN,
          user_id: SchemaDefinition.integer,
          username: SchemaDefinition.string,
          name: SchemaDefinition.string(nullable: true),
          email: SchemaDefinition.string,
          active: SchemaDefinition::BOOLEAN,
          approved: SchemaDefinition::BOOLEAN,
          avatar_updated: SchemaDefinition::BOOLEAN,
        )

      def self.call(arguments:, request_context:)
        ToolHelpers.text_and_structured(create!(arguments, guardian: request_context.guardian))
      end

      def self.check!(arguments, guardian:)
        guardian.ensure_is_admin!

        if (error = UserCreator.registration_error(invite_code: arguments["invite_code"]))
          raise ToolError, I18n.t(error)
        end

        candidate = User.new
        field_error =
          UserCreator.assign_signup_fields(candidate, signup_only: false) do |field|
            UserCreator.clean_custom_field_values(
              field,
              arguments.dig("user_fields", field.id.to_s),
            )
          end
        raise ToolError, candidate.errors.full_messages.to_sentence if field_error

        if arguments["upload_id"].present?
          upload = Upload.find_by(id: arguments["upload_id"])
          if !upload ||
               (
                 upload.user_id != guardian.user.id &&
                   !UserUpload.exists?(upload_id: upload.id, user_id: guardian.user.id)
               )
            raise ToolError, I18n.t("mcp.errors.upload_not_found")
          end
        end

        email = Email.downcase(arguments.fetch("email"))
        password = arguments.fetch("password")
        raise ToolError, User.new.errors.full_message(:password, :blank) if password.blank?

        staged_user = User.where(staged: true).find_by_email(email)
        if staged_user
          staged_user.assign_attributes(
            staged: false,
            username: arguments.fetch("username"),
            name: arguments.fetch("name"),
            password:,
          )
          candidate = staged_user
        else
          candidate.assign_attributes(
            email:,
            username: arguments.fetch("username"),
            name: arguments.fetch("name"),
            password:,
          )
        end
        candidate.password_required!
        if !candidate.valid?
          raise ToolError,
                candidate.errors.full_messages.to_sentence.presence ||
                  I18n.t("mcp.errors.user_create_failed")
        end

        nil
      end

      def self.create!(arguments, guardian:)
        user = UserCreator.create(guardian, arguments)
        if !user.persisted? || user.errors.present?
          message =
            user.errors.full_messages.to_sentence.presence ||
              I18n.t("mcp.errors.user_create_failed")
          raise ToolError, message
        end

        {
          created: true,
          user_id: user.id,
          username: user.username,
          name: user.name,
          email: user.email,
          active: user.active?,
          approved: user.approved?,
          avatar_updated: arguments["upload_id"].present?,
        }
      rescue UserCreator::UploadNotFound
        raise ToolError, I18n.t("mcp.errors.upload_not_found")
      end
    end

    class ManageUserActivation
      REQUIRED_SCOPES = [Scopes::USERS_WRITE].freeze
      ACTIONS = %w[activate approve activate_and_approve deactivate].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          username: SchemaDefinition.string(min_length: 1, max_length: 60),
          action: SchemaDefinition.string(enum: ACTIONS),
          confirm: {
            const: true,
          },
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          success: SchemaDefinition::BOOLEAN,
          username: SchemaDefinition.string,
          requested_action: SchemaDefinition.string,
          completed_actions: SchemaDefinition.array(items: SchemaDefinition.string),
          active: SchemaDefinition::BOOLEAN,
          approved: SchemaDefinition::BOOLEAN,
        )

      def self.call(arguments:, request_context:)
        ToolHelpers.text_and_structured(manage!(arguments, guardian: request_context.guardian))
      end

      def self.check!(arguments, guardian:)
        guardian.ensure_is_staff!
        user = User.find_by_username(arguments.fetch("username"))
        raise ToolError, I18n.t("mcp.errors.user_not_found") if user.blank?

        case arguments.fetch("action")
        when "activate"
          guardian.ensure_can_activate!(user)
        when "approve"
          guardian.ensure_can_approve!(user)
        when "activate_and_approve"
          guardian.ensure_can_activate!(user)
          raise Discourse::InvalidAccess if user.approved?
        when "deactivate"
          guardian.ensure_can_deactivate!(user)
          if ReviewableUser.pending.exists?(target: user)
            raise ToolError, I18n.t("mcp.errors.user_deactivation_pending_review")
          end
        else
          raise ToolError, I18n.t("mcp.errors.invalid_arguments")
        end

        user
      end

      def self.manage!(arguments, guardian:, log_context: "MCP user activation")
        user = User.find_by_username(arguments.fetch("username"))
        raise ToolError, I18n.t("mcp.errors.user_not_found") if user.blank?

        action = arguments.fetch("action")
        completed_actions = action == "activate_and_approve" ? %w[activate approve] : [action]
        User.transaction do
          completed_actions.each do |completed_action|
            perform_action(completed_action, guardian, user, log_context:)
          end
        end
        user.reload
        {
          success: true,
          username: user.username,
          requested_action: action,
          completed_actions:,
          active: user.active?,
          approved: user.approved?,
        }
      rescue UserDeactivator::PendingReview
        raise ToolError, I18n.t("mcp.errors.user_deactivation_pending_review")
      end

      def self.perform_action(action, guardian, user, log_context:)
        case action
        when "activate"
          UserActivator.activate(guardian, user)
        when "approve"
          UserApprover.approve(guardian, user)
        when "deactivate"
          UserDeactivator.deactivate(guardian, user, context: { context: log_context })
        else
          raise ToolError, I18n.t("mcp.errors.invalid_arguments")
        end
      end
      private_class_method :perform_action
    end

    class ListDirectoryItems
      REQUIRED_SCOPES = [Scopes::CONTENT_READ].freeze
      PAGE_SIZE = ::DirectoryItemsQuery::PAGE_SIZE
      PAGE_LIMIT = ::DirectoryItemsQuery::PAGE_LIMIT
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[period],
          period: SchemaDefinition.string(enum: %w[daily weekly monthly quarterly yearly all]),
          order: SchemaDefinition.string(pattern: "^[a-z0-9_]+$"),
          ascending: SchemaDefinition::BOOLEAN,
          group: SchemaDefinition.string(min_length: 1),
          page: SchemaDefinition.integer(minimum: 0, maximum: PAGE_LIMIT, default: 0),
          limit: SchemaDefinition.integer(minimum: 1, maximum: PAGE_SIZE, default: PAGE_SIZE),
          name: SchemaDefinition.string,
          username: SchemaDefinition.string,
          exclude_groups:
            SchemaDefinition.array(items: SchemaDefinition.string(min_length: 1), max_items: 50),
          exclude_usernames:
            SchemaDefinition.array(items: SchemaDefinition.string(min_length: 1), max_items: 100),
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          directory_items: SchemaDefinition.array(items: SchemaDefinition::OBJECT),
          meta: SchemaDefinition::OBJECT,
        )

      def self.call(arguments:, request_context:)
        ToolHelpers.text_and_structured(list!(arguments, guardian: request_context.guardian))
      end

      def self.list!(arguments, guardian:)
        unless SiteSetting.enable_user_directory?
          raise DiscourseMcp::ToolError, I18n.t("mcp.errors.user_directory_disabled")
        end

        period = arguments.fetch("period")
        period_type = DirectoryItem.period_types[period.to_sym]
        raise DiscourseMcp::ToolError, I18n.t("mcp.errors.invalid_directory_period") if !period_type

        page = arguments.fetch("page", 0)
        limit = arguments.fetch("limit", DirectoryItemsQuery::PAGE_SIZE)
        begin
          query_result =
            ::DirectoryItemsQuery.new(user: guardian.user, guardian:).call(
              period_type:,
              group_name: arguments["group"],
              exclude_group_names: arguments["exclude_groups"],
              exclude_usernames: arguments["exclude_usernames"],
              order: arguments["order"],
              ascending: arguments.fetch("ascending", false),
              name: arguments["name"],
              username: arguments["username"],
              page:,
              limit:,
            )
        rescue ::DirectoryItemsQuery::GroupNotFound, Discourse::InvalidAccess
          raise DiscourseMcp::ToolError, I18n.t("mcp.errors.group_not_found")
        end
        rows =
          query_result.items.map do |item|
            item_json(item, period_type, query_result.active_column_names)
          end
        has_more = (page + 1) * limit < query_result.total

        {
          directory_items: rows,
          meta: {
            page:,
            limit:,
            returned: rows.length,
            total: query_result.total,
            has_more:,
            next_page: has_more ? page + 1 : nil,
            last_updated_at: query_result.last_updated_at&.iso8601,
          },
        }
      end

      def self.item_json(item, period_type, active_attributes)
        user = item.user
        result = {
          id: user.id,
          user: {
            id: user.id,
            username: user.username,
            name: SiteSetting.enable_names? ? user.name : nil,
            avatar_template: user.avatar_template,
            primary_group_name: user.primary_group&.name,
          },
          time_read:
            period_type == DirectoryItem.period_types[:all] ? item.user_stat&.time_read : nil,
        }
        DirectoryColumn.automatic_column_names.each do |attribute|
          result[attribute] = (
            if active_attributes.include?(attribute)
              item.public_send(attribute)
            else
              nil
            end
          )
        end
        result
      end
      private_class_method :item_json
    end

    class GetUser
      REQUIRED_SCOPES = [Scopes::CONTENT_READ].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(username: SchemaDefinition.string(min_length: 1, max_length: 60))
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          id: SchemaDefinition.integer,
          username: SchemaDefinition.string,
          name: SchemaDefinition.string(nullable: true),
          trust_level: SchemaDefinition.integer,
          created_at: SchemaDefinition.string,
          bio: SchemaDefinition.string,
          admin: SchemaDefinition::BOOLEAN,
          moderator: SchemaDefinition::BOOLEAN,
        )

      def self.call(arguments:, request_context:)
        ToolHelpers.text_and_structured(
          read!(arguments.fetch("username"), guardian: request_context.guardian),
        )
      end

      def self.read!(username, guardian:)
        user = ToolHelpers.visible_user!(username, guardian)

        {
          id: user.id,
          username: user.username,
          name: SiteSetting.enable_names? ? user.name : nil,
          trust_level: user.trust_level,
          created_at: user.created_at.iso8601,
          bio: user.user_profile.bio_raw.to_s.first(500),
          admin: user.admin,
          moderator: user.moderator,
        }
      end
    end

    class ListUserPosts
      REQUIRED_SCOPES = [Scopes::CONTENT_READ].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[username],
          username: SchemaDefinition.string(min_length: 1, max_length: 60),
          page: SchemaDefinition.integer(minimum: 0),
          limit: SchemaDefinition.integer(minimum: 1, maximum: 50),
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          posts: SchemaDefinition.array(items: SchemaDefinition::OBJECT),
          meta: SchemaDefinition::OBJECT,
        )

      def self.call(arguments:, request_context:)
        ToolHelpers.text_and_structured(
          list!(
            arguments.fetch("username"),
            guardian: request_context.guardian,
            page: arguments["page"],
            limit: arguments["limit"],
          ),
        )
      end

      def self.list!(username, guardian:, page: nil, limit: nil)
        user = ToolHelpers.visible_user!(username, guardian)
        unless guardian.can_see_user_actions?(user, [UserAction::NEW_TOPIC, UserAction::REPLY])
          raise DiscourseMcp::ToolError, I18n.t("mcp.errors.user_not_found")
        end

        page ||= 0
        limit ||= 30
        actions =
          UserAction.stream(
            user_id: user.id,
            user:,
            offset: page * limit,
            limit: limit + 1,
            action_types: [UserAction::NEW_TOPIC, UserAction::REPLY],
            guardian:,
            ignore_private_messages: true,
          ).to_a
        has_more = actions.length > limit
        posts = actions.first(limit).map { |action| ToolHelpers.user_post_json(action) }

        { posts:, meta: { page:, limit:, has_more: } }
      end
    end

    class GetUserSummary
      REQUIRED_SCOPES = [Scopes::CONTENT_READ].freeze
      METRICS = %i[
        likes_given
        likes_received
        topics_entered
        posts_read_count
        days_visited
        topic_count
        post_count
        time_read
        recent_time_read
        bookmark_count
        can_see_summary_stats
        can_see_user_actions
      ].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(username: SchemaDefinition.string(min_length: 1, max_length: 60))
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          username: SchemaDefinition.string,
          likes_given: SchemaDefinition::ANY,
          likes_received: SchemaDefinition::ANY,
          topics_entered: SchemaDefinition::ANY,
          posts_read_count: SchemaDefinition::ANY,
          days_visited: SchemaDefinition::ANY,
          topic_count: SchemaDefinition::ANY,
          post_count: SchemaDefinition::ANY,
          time_read: SchemaDefinition::ANY,
          recent_time_read: SchemaDefinition::ANY,
          bookmark_count: SchemaDefinition::ANY,
          can_see_summary_stats: SchemaDefinition::ANY,
          can_see_user_actions: SchemaDefinition::ANY,
          top_topics: SchemaDefinition.array(items: SchemaDefinition::OBJECT),
          top_replies: SchemaDefinition.array(items: SchemaDefinition::OBJECT),
          top_links: SchemaDefinition.array(items: SchemaDefinition::OBJECT),
          most_liked_by_users: SchemaDefinition.array(items: SchemaDefinition::OBJECT),
          most_liked_users: SchemaDefinition.array(items: SchemaDefinition::OBJECT),
          most_replied_to_users: SchemaDefinition.array(items: SchemaDefinition::OBJECT),
          top_categories: SchemaDefinition.array(items: SchemaDefinition::OBJECT),
          badges: SchemaDefinition.array(items: SchemaDefinition::OBJECT),
        )

      def self.call(arguments:, request_context:)
        ToolHelpers.text_and_structured(
          read!(arguments.fetch("username"), guardian: request_context.guardian),
        )
      end

      def self.read!(username, guardian:)
        user = ToolHelpers.visible_user!(username, guardian)
        summary =
          UserSummarySerializer.new(UserSummary.new(user, guardian), scope: guardian, root: false)
        serialized = summary.as_json.deep_symbolize_keys
        result = { username: user.username }
        METRICS.each { |metric| result[metric] = serialized[metric] }
        result[:top_topics] = serialized[:topics] || []
        result[:top_replies] = serialized[:replies] || []
        result[:top_links] = serialized[:links] || []
        result[:most_liked_by_users] = serialized[:most_liked_by_users] || []
        result[:most_liked_users] = serialized[:most_liked_users] || []
        result[:most_replied_to_users] = serialized[:most_replied_to_users] || []
        result[:top_categories] = serialized[:top_categories] || []
        result[:badges] = serialized[:badges] || []
        result
      end
    end

    class ListUserActions
      REQUIRED_SCOPES = [Scopes::CONTENT_READ].freeze
      ACTION_TYPES = {
        "likes" => 1,
        "was_liked" => 2,
        "topics" => 4,
        "replies" => 5,
        "responses" => 6,
        "mentions" => 7,
        "quotes" => 9,
        "edits" => 11,
        "private_messages_sent" => 12,
        "private_messages_received" => 13,
        "solved" => 15,
        "assigned" => 16,
        "linked" => 17,
      }.freeze
      ACTION_NAMES = ACTION_TYPES.invert.freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[username],
          username: SchemaDefinition.string(min_length: 1, max_length: 60),
          acting_username: SchemaDefinition.string(min_length: 1, max_length: 60),
          action_types:
            SchemaDefinition.array(
              items: SchemaDefinition.string(enum: ACTION_TYPES.keys),
              min_items: 1,
              unique_items: true,
            ),
          offset: SchemaDefinition.integer(minimum: 0),
          limit: SchemaDefinition.integer(minimum: 1, maximum: 100),
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          actions: SchemaDefinition.array(items: SchemaDefinition::OBJECT),
          categories: SchemaDefinition.array(items: SchemaDefinition::OBJECT),
          meta: SchemaDefinition::OBJECT,
        )

      def self.call(arguments:, request_context:)
        ToolHelpers.text_and_structured(
          list!(arguments, guardian: request_context.guardian) do
            request_context.has_scopes?(Scopes::PRIVATE_MESSAGES_READ)
          end,
        )
      end

      # The block says whether private message activity can be included. Without one, it never is.
      def self.list!(arguments, guardian:)
        user = ToolHelpers.visible_user!(arguments.fetch("username"), guardian)
        requested_types = Array(arguments["action_types"]).map { |name| ACTION_TYPES.fetch(name) }
        if !guardian.can_see_user_actions?(user, requested_types)
          raise DiscourseMcp::ToolError, I18n.t("mcp.errors.user_not_found")
        end

        action_types = requested_types
        if action_types.empty? && !guardian.can_see_user_actions?(user, UserAction.private_types)
          action_types = UserAction.types.values - UserAction.private_types
        end

        offset = arguments.fetch("offset", 0)
        limit = arguments.fetch("limit", 30)
        actions =
          UserAction.stream(
            user_id: user.id,
            user:,
            offset:,
            limit: limit + 1,
            action_types:,
            guardian:,
            ignore_private_messages: arguments["action_types"].blank? || !block_given? || !yield,
            acting_username: arguments["acting_username"],
          ).to_a
        has_more = actions.length > limit
        rows = actions.first(limit).map { |action| action_json(action) }
        categories = categories_json(actions.first(limit), guardian)

        {
          actions: rows,
          categories:,
          meta: {
            offset:,
            limit:,
            returned: rows.length,
            has_more:,
            next_offset: has_more ? offset + rows.length : nil,
          },
        }
      end

      def self.action_json(action)
        ToolHelpers.user_post_json(action).merge(
          action_type: ACTION_NAMES.fetch(action.action_type, "unknown"),
          action_type_id: action.action_type,
          id: action.id,
          post_id: action.post_id,
          username: action.username,
          acting_username: action.acting_username,
          target_username: action.target_username,
        )
      end
      private_class_method :action_json

      def self.categories_json(actions, guardian)
        category_ids = actions.filter_map(&:category_id).uniq
        return [] if category_ids.empty?

        Category
          .secured(guardian)
          .with_parents(category_ids)
          .map do |category|
            {
              id: category.id,
              name: category.name,
              slug: category.slug,
              parent_category_id: category.parent_category_id,
            }
          end
      end
      private_class_method :categories_json
    end

    class UpdateUser
      REQUIRED_SCOPES = [Scopes::PROFILE_WRITE].freeze
      PROFILE_FIELDS = %w[
        name
        bio_raw
        location
        website
        title
        date_of_birth
        locale
        profile_background_upload_url
        card_background_upload_url
      ].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[username],
          username: SchemaDefinition.string(min_length: 1, max_length: 60),
          name: SchemaDefinition.string(max_length: 255),
          bio_raw: SchemaDefinition.string(max_length: 3_000),
          location: SchemaDefinition.string(max_length: 1_000),
          website: SchemaDefinition.string(max_length: 2_048),
          title: SchemaDefinition.string(max_length: 255),
          date_of_birth: SchemaDefinition.string(format: "date"),
          locale: SchemaDefinition.string(max_length: 20),
          profile_background_upload_url: SchemaDefinition.string(max_length: 2_048),
          card_background_upload_url: SchemaDefinition.string(max_length: 2_048),
          upload_id: SchemaDefinition.integer(minimum: 1),
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          success: SchemaDefinition::BOOLEAN,
          username: SchemaDefinition.string,
          updated_fields: SchemaDefinition.array(items: SchemaDefinition.string),
          avatar_updated: SchemaDefinition::BOOLEAN,
          user: SchemaDefinition::OBJECT,
        )

      def self.call(arguments:, request_context:)
        ToolHelpers.text_and_structured(update!(arguments, guardian: request_context.guardian))
      end

      def self.update!(arguments, guardian:)
        actor = guardian.user or raise Discourse::InvalidAccess
        user = User.find_by_username(arguments.fetch("username"))
        raise Discourse::InvalidAccess if user.blank? || user.id != actor.id

        attributes = arguments.slice(*PROFILE_FIELDS).symbolize_keys
        upload = avatar_upload(arguments["upload_id"], user, guardian)
        if attributes.empty? && upload.blank?
          raise ToolError, I18n.t("mcp.errors.user_update_required")
        end
        validate_background_uploads!(attributes, user, request_context.guardian)

        User.transaction(requires_new: true) do
          updated = UserUpdater.new(actor, user).update(attributes)
          raise ToolError, user.errors.full_messages.join(", ") if !updated
          UserAvatarUpdater.update(guardian, user, upload) if upload
        end

        user.reload
        {
          success: true,
          username: user.username,
          updated_fields: attributes.keys.map(&:to_s) + (upload ? ["upload_id"] : []),
          avatar_updated: upload.present?,
          user: {
            id: user.id,
            username: user.username,
            name: user.name,
            bio_raw: user.user_profile.bio_raw,
            location: user.user_profile.location,
            website: user.user_profile.website,
            title: user.title,
            date_of_birth: user.date_of_birth&.iso8601,
            locale: user.locale,
          },
        }
      end

      def self.avatar_upload(upload_id, user, guardian)
        return if upload_id.blank?
        guardian.ensure_can_pick_avatar_source!(user, "custom")
        upload = Upload.find_by(id: upload_id, user_id: user.id)
        raise ToolError, I18n.t("mcp.errors.upload_not_found") if upload.blank?

        upload
      end
      private_class_method :avatar_upload

      def self.validate_background_uploads!(attributes, user, guardian)
        %i[profile_background_upload_url card_background_upload_url].each do |field|
          next if !attributes.key?(field) || attributes[field].blank?

          upload = Upload.get_from_url(attributes[field])
          if upload.blank? || upload.user_id != user.id ||
               (upload.secure? && !guardian.can_see_upload?(upload))
            raise ToolError, I18n.t("mcp.errors.upload_not_found")
          end
        end
      end
      private_class_method :validate_background_uploads!
    end

    class SetUserStatus
      REQUIRED_SCOPES = [Scopes::CONTENT_WRITE].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: [],
          clear: SchemaDefinition::BOOLEAN,
          description: SchemaDefinition.string(max_length: 100),
          emoji: SchemaDefinition.string(max_length: 100),
          ends_at: SchemaDefinition.string(format: "date-time"),
        ).merge(
          oneOf: [
            { properties: { clear: { const: true } }, required: %w[clear] },
            { properties: { clear: { enum: [false] } }, required: %w[description emoji] },
          ],
        )
      OUTPUT_SCHEMA = SchemaDefinition.object(success: SchemaDefinition::BOOLEAN)

      def self.call(arguments:, request_context:)
        user = request_context.user or raise Discourse::InvalidAccess
        ToolHelpers.text_and_structured(set!(arguments, user:))
      end

      def self.set!(arguments, user:)
        raise Discourse::InvalidAccess if !SiteSetting.enable_user_status

        if arguments.fetch("clear", false)
          user.clear_status!
        else
          user.set_status!(
            arguments.fetch("description"),
            arguments.fetch("emoji"),
            arguments["ends_at"],
          )
        end
        { success: true }
      rescue ActiveRecord::RecordInvalid => e
        raise ToolError, e.record.errors.full_messages.join(", ")
      end
    end
  end
end
