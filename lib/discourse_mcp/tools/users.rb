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
        user = request_context.guardian.user
        ToolHelpers.text_and_structured(
          id: user.id,
          username: user.username,
          name: user.name,
          trust_level: user.trust_level,
          admin: user.admin,
          moderator: user.moderator,
          scopes: request_context.scopes.to_a.sort,
          resource: DiscourseMcp.resource_url,
        )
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
        guardian = request_context.guardian
        raise Discourse::InvalidAccess if !guardian.is_staff?

        page = arguments.fetch("page", 0)
        limit = arguments.fetch("limit", 100)
        include_emails = arguments.fetch("include_emails", false) && guardian.can_check_emails?(nil)
        result =
          AdminUserIndexQuery.page_for_staff(
            guardian:,
            params: {
              query: arguments.fetch("query", "active"),
              filter: arguments["filter"],
              order: arguments["order"],
              asc: arguments.fetch("ascending", false),
            },
            page:,
            limit:,
            include_emails:,
          )
        users = result.users
        has_more = result.has_more

        if include_emails
          StaffActionLogger.new(guardian.user).log_show_emails(users, context: "MCP user listing")
        end

        rows = users.map { |user| user_json(user, guardian, include_emails:) }
        ToolHelpers.text_and_structured(
          users: rows,
          meta: {
            page:,
            limit:,
            returned: rows.length,
            has_more:,
            next_page: has_more ? page + 1 : nil,
          },
        )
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
        user = UserCreator.create(request_context.guardian, arguments)
        if !user.persisted? || user.errors.present?
          message =
            user.errors.full_messages.to_sentence.presence ||
              I18n.t("mcp.errors.user_create_failed")
          raise ToolError, message
        end

        ToolHelpers.text_and_structured(
          created: true,
          user_id: user.id,
          username: user.username,
          name: user.name,
          email: user.email,
          active: user.active?,
          approved: user.approved?,
          avatar_updated: arguments["upload_id"].present?,
        )
      rescue UserCreator::UploadNotFound
        raise ToolError, I18n.t("mcp.errors.upload_not_found")
      end
    end

    class ManageUserActivation
      REQUIRED_SCOPES = [Scopes::USERS_WRITE].freeze
      ACTIONS = UserActivation::ACTIONS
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
        user = User.find_by_username(arguments.fetch("username"))
        raise ToolError, I18n.t("mcp.errors.user_not_found") if user.blank?

        action = arguments.fetch("action")
        completed_actions =
          UserActivation.change(
            request_context.guardian,
            user,
            action:,
            context: {
              context: "MCP user activation",
            },
          )
        user.reload
        ToolHelpers.text_and_structured(
          success: true,
          username: user.username,
          requested_action: action,
          completed_actions:,
          active: user.active?,
          approved: user.approved?,
        )
      rescue UserDeactivator::PendingReview
        raise ToolError, I18n.t("mcp.errors.user_deactivation_pending_review")
      end
    end

    class ListDirectoryItems
      REQUIRED_SCOPES = [Scopes::CONTENT_READ].freeze
      PAGE_SIZE = ::DirectoryItemsQuery::PAGE_SIZE
      PAGE_LIMIT = ::DirectoryItemsQuery::PAGE_LIMIT
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[period],
          period: SchemaDefinition.string(enum: ::DirectoryItemsQuery::PERIODS),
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
        page = arguments.fetch("page", 0)
        limit = arguments.fetch("limit", DirectoryItemsQuery::PAGE_SIZE)
        query_result =
          ::DirectoryItemsQuery.new(
            user: request_context.user,
            guardian: request_context.guardian,
          ).list(
            period: arguments.fetch("period"),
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
        rows =
          query_result.items.map do |item|
            item_json(item, query_result.period_type, query_result.active_column_names)
          end
        next_page = query_result.next_page

        ToolHelpers.text_and_structured(
          directory_items: rows,
          meta: {
            page:,
            limit:,
            returned: rows.length,
            total: query_result.total,
            has_more: next_page.present?,
            next_page:,
            last_updated_at: query_result.last_updated_at&.iso8601,
          },
        )
      rescue ::DirectoryItemsQuery::Disabled
        raise DiscourseMcp::ToolError, I18n.t("mcp.errors.user_directory_disabled")
      rescue ::DirectoryItemsQuery::InvalidPeriod
        raise DiscourseMcp::ToolError, I18n.t("mcp.errors.invalid_directory_period")
      rescue ::DirectoryItemsQuery::GroupNotFound, ::DirectoryItemsQuery::GroupAccessDenied
        raise DiscourseMcp::ToolError, I18n.t("mcp.errors.group_not_found")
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
        user = ToolHelpers.visible_user!(arguments.fetch("username"), request_context.guardian)

        details = {
          id: user.id,
          username: user.username,
          name: SiteSetting.enable_names? ? user.name : nil,
          trust_level: user.trust_level,
          created_at: user.created_at.iso8601,
          bio: user.user_profile.bio_raw.to_s.first(500),
          admin: user.admin,
          moderator: user.moderator,
        }
        ToolHelpers.text_and_structured(details)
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
        page = arguments.fetch("page", 0)
        limit = arguments.fetch("limit", UserProfileReadQuery::DEFAULT_POST_LIMIT)
        result =
          UserProfileReadQuery.posts(
            username: arguments.fetch("username"),
            guardian: request_context.guardian,
            page:,
            limit:,
          )
        raise DiscourseMcp::ToolError, I18n.t("mcp.errors.user_not_found") unless result
        posts = result.actions.map { |action| ToolHelpers.user_post_json(action) }

        ToolHelpers.text_and_structured(posts:, meta: { page:, limit:, has_more: result.has_more })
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
        guardian = request_context.guardian
        user = ToolHelpers.visible_user!(arguments.fetch("username"), guardian)
        summary = UserSummarySerializer.new(UserSummary.new(user, guardian), scope: guardian)
        serialized = summary.as_json.deep_symbolize_keys
        attributes = serialized.fetch(:user_summary)
        topics_by_id =
          serialized
            .fetch(:topics, [])
            .each_with_object({}) { |topic, topics| topics[topic[:id]] ||= topic }
        result = { username: user.username }
        METRICS.each { |metric| result[metric] = attributes[metric] }
        result[:top_topics] = Array(attributes[:topic_ids]).filter_map { |id| topics_by_id[id] }
        result[:top_replies] = attributes[:replies] || []
        result[:top_links] = attributes[:links] || []
        result[:most_liked_by_users] = attributes[:most_liked_by_users] || []
        result[:most_liked_users] = attributes[:most_liked_users] || []
        result[:most_replied_to_users] = attributes[:most_replied_to_users] || []
        result[:top_categories] = attributes[:top_categories] || []
        result[:badges] = attributes[:badges] || []
        ToolHelpers.text_and_structured(result)
      end
    end

    class ListUserActions
      REQUIRED_SCOPES = [Scopes::CONTENT_READ].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[username],
          username: SchemaDefinition.string(min_length: 1, max_length: 60),
          acting_username: SchemaDefinition.string(min_length: 1, max_length: 60),
          action_types:
            SchemaDefinition.array(
              items: SchemaDefinition.string(enum: UserProfileReadQuery::ACTIVITY_TYPES.keys),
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
        guardian = request_context.guardian
        offset = arguments.fetch("offset", 0)
        limit = arguments.fetch("limit", UserProfileReadQuery::DEFAULT_POST_LIMIT)
        page =
          UserProfileReadQuery.actions(
            username: arguments.fetch("username"),
            guardian:,
            action_types: arguments["action_types"],
            acting_username: arguments["acting_username"],
            offset:,
            limit:,
            include_private_messages: request_context.has_scopes?(Scopes::PRIVATE_MESSAGES_READ),
          )
        raise DiscourseMcp::ToolError, I18n.t("mcp.errors.user_not_found") unless page

        rows = page.actions.map { |action| action_json(action) }
        categories = categories_json(page.actions, guardian)

        ToolHelpers.text_and_structured(
          actions: rows,
          categories:,
          meta: {
            offset:,
            limit:,
            returned: rows.length,
            has_more: page.has_more,
            next_offset: page.has_more ? offset + rows.length : nil,
          },
        )
      end

      def self.action_json(action)
        ToolHelpers.user_post_json(action).merge(
          action_type: UserProfileReadQuery.activity_name(action.action_type),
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
        result =
          UserUpdater.update_own_profile!(
            guardian: request_context.guardian,
            username: arguments.fetch("username"),
            attributes: arguments.symbolize_keys,
            upload_id: arguments["upload_id"],
          )
        user = result.user
        ToolHelpers.text_and_structured(
          success: true,
          username: user.username,
          updated_fields: result.fields,
          avatar_updated: result.avatar_updated,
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
        )
      rescue UserUpdater::OwnProfileUpdateFailed => error
        raise ToolError, error.code ? I18n.t("mcp.errors.#{error.code}") : error.message
      end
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
        clear = arguments.fetch("clear", false)
        user.update_status!(
          clear:,
          description: (arguments.fetch("description") unless clear),
          emoji: (arguments.fetch("emoji") unless clear),
          ends_at: arguments["ends_at"],
        )
        ToolHelpers.text_and_structured(success: true)
      end
    end
  end
end
