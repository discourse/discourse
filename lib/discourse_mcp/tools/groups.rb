# frozen_string_literal: true

require "group_directory_query"

module DiscourseMcp
  module Tools
    module GroupSupport
      SAFE_DETAIL_FIELDS = %i[
        id
        automatic
        name
        display_name
        user_count
        mentionable_level
        messageable_level
        visibility_level
        primary_group
        title
        grant_trust_level
        has_messages
        flair_url
        flair_bg_color
        flair_color
        bio_raw
        bio_cooked
        bio_excerpt
        public_admission
        public_exit
        allow_membership_requests
        full_name
        default_notification_level
        membership_request_template
        is_group_user
        is_group_owner
        is_group_owner_display
        members_visibility_level
        can_see_members
        can_admin_group
        can_edit_group
        publish_read_state
        automatic_membership_email_domains
        watching_category_ids
        tracking_category_ids
        watching_first_post_category_ids
        regular_category_ids
        muted_category_ids
        watching_tags
        watching_first_post_tags
        tracking_tags
        regular_tags
        muted_tags
        mentionable
        messageable
        flair_icon
        flair_type
        message_count
        allow_unknown_sender_topic_replies
        associated_group_ids
      ].freeze

      NAME_SCHEMA = SchemaDefinition.string(min_length: 1, max_length: 100).freeze
      PAGINATION_PROPERTIES = {
        limit: SchemaDefinition.integer(minimum: 1, maximum: 100),
        offset: SchemaDefinition.integer(minimum: 0),
      }.freeze
      ID_SCHEMA = SchemaDefinition.integer(minimum: 1).freeze

      module_function

      def find_visible!(arguments, guardian)
        GroupDirectoryQuery.find_visible(guardian, id: arguments["id"], name: arguments["name"]) or
          raise ToolError, I18n.t("mcp.errors.group_not_found")
      end

      def find_managed!(group_id, guardian)
        find_visible!({ "id" => group_id }, guardian)
      end

      def user_selectors!(arguments)
        GroupMutations.require_tool_selectors!(
          usernames: arguments["usernames"],
          user_ids: arguments["user_ids"],
          user_emails: arguments["user_emails"],
          limit: ManageGroupMembers::MAX_SELECTED_USERS,
        )
      rescue GroupMutations::InvalidSelectors => error
        raise ToolError, error.message
      end

      def group_json(group, guardian, membership:, can_see_members:)
        is_group_owner = membership&.owner? || false
        can_admin_group = guardian.can_admin_group?(group, is_group_owner:)
        {
          id: group.id,
          name: group.name,
          full_name: group.full_name,
          title: group.title,
          automatic: group.automatic,
          user_count: can_see_members ? group.user_count : nil,
          visibility_level: group.visibility_level,
          members_visibility_level: group.members_visibility_level,
          mentionable_level: group.mentionable_level,
          messageable_level: group.messageable_level,
          public_admission: group.public_admission,
          public_exit: group.public_exit,
          allow_membership_requests: group.allow_membership_requests,
          bio_excerpt: group.bio_cooked.present? ? PrettyText.excerpt(group.bio_cooked, 200) : nil,
          is_group_user: membership.present?,
          is_group_owner:,
          can_see_members:,
          can_edit_group: guardian.can_edit_group?(group, is_group_owner:),
          can_admin_group:,
        }
      end

      def group_detail_json(group, guardian)
        GroupShowSerializer
          .new(group, scope: guardian, root: false)
          .as_json
          .slice(*SAFE_DETAIL_FIELDS)
      end
    end

    class ListGroups
      REQUIRED_SCOPES = [Scopes::GROUPS_READ].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: [],
          page: SchemaDefinition.integer(minimum: 0),
          limit: GroupSupport::PAGINATION_PROPERTIES[:limit],
          order: SchemaDefinition.string(enum: %w[name user_count]),
          ascending: SchemaDefinition::BOOLEAN,
          filter: SchemaDefinition.string(min_length: 1, max_length: 100),
          username: SchemaDefinition.string(min_length: 1, max_length: 60),
          type: SchemaDefinition.string(enum: %w[my owner public close automatic non_automatic]),
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          groups: SchemaDefinition.array(items: SchemaDefinition::OBJECT),
          meta: SchemaDefinition::OBJECT,
        )

      def self.call(arguments:, request_context:)
        guardian = request_context.guardian
        page = arguments.fetch("page", 0)
        limit = arguments.fetch("limit", 36)
        result =
          GroupDirectoryQuery.new(
            user: request_context.user,
            guardian:,
            modifier_context: request_context,
          ).call(
            username: arguments["username"],
            filter: arguments["filter"],
            type: arguments["type"],
            order: arguments["order"],
            ascending: arguments.fetch("ascending", true),
            page:,
            limit:,
          )
        groups = result.groups
        member_visible_group_ids =
          Group
            .where(id: groups.map(&:id))
            .members_visible_groups(
              guardian.user,
              nil,
              include_pseudogroups: true,
              include_everyone: true,
            )
            .pluck(:id)
            .to_set

        ToolHelpers.text_and_structured(
          groups:
            groups.map do |group|
              GroupSupport.group_json(
                group,
                guardian,
                membership: result.memberships[group.id],
                can_see_members: member_visible_group_ids.include?(group.id),
              )
            end,
          meta: {
            page:,
            limit:,
            total: result.total,
            has_more: (page + 1) * limit < result.total,
          },
        )
      rescue Discourse::NotFound
        raise ToolError, I18n.t("mcp.errors.group_not_found")
      end
    end

    class GetGroup
      REQUIRED_SCOPES = [Scopes::GROUPS_READ].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: [],
          id: SchemaDefinition.integer(minimum: 1),
          name: GroupSupport::NAME_SCHEMA,
        )
      OUTPUT_SCHEMA = SchemaDefinition.object(group: SchemaDefinition::OBJECT)

      def self.call(arguments:, request_context:)
        group = GroupSupport.find_visible!(arguments, request_context.guardian)
        ToolHelpers.text_and_structured(
          group: GroupSupport.group_detail_json(group, request_context.guardian),
        )
      end
    end

    class ListGroupMembers
      REQUIRED_SCOPES = [Scopes::GROUPS_READ].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[name],
          name: GroupSupport::NAME_SCHEMA,
          **GroupSupport::PAGINATION_PROPERTIES,
          filter: SchemaDefinition.string(min_length: 1, max_length: 100),
          order: SchemaDefinition.string(enum: %w[username last_posted_at last_seen_at added_at]),
          ascending: SchemaDefinition::BOOLEAN,
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          members: SchemaDefinition.array(items: SchemaDefinition::OBJECT),
          meta: SchemaDefinition::OBJECT,
        )

      def self.call(arguments:, request_context:)
        guardian = request_context.guardian
        group = GroupSupport.find_visible!({ "name" => arguments.fetch("name") }, guardian)
        offset = arguments.fetch("offset", 0)
        limit = arguments.fetch("limit", 50)
        result =
          GroupDirectoryQuery.member_page(
            group,
            guardian:,
            offset:,
            limit:,
            filter: arguments["filter"],
            order: arguments.fetch("order", "username"),
            ascending: arguments.fetch("ascending", true),
          )
        total = result.total

        ToolHelpers.text_and_structured(
          members:
            result.users.map do |member|
              membership = result.memberships.fetch(member.id)
              member_json = {
                id: member.id,
                username: member.username,
                name: SiteSetting.enable_names? ? member.name : nil,
                owner: membership.owner,
                added_at: membership.created_at.iso8601,
              }
              if guardian.can_see_profile?(member)
                member_json[:last_posted_at] = member.last_posted_at&.iso8601
                member_json[:last_seen_at] = member.last_seen_at&.iso8601
              end
              member_json
            end,
          meta: {
            offset:,
            limit:,
            total:,
            has_more: offset + limit < total,
          },
        )
      end
    end

    class ListGroupMembershipRequests
      REQUIRED_SCOPES = [Scopes::GROUPS_READ].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[name],
          name: GroupSupport::NAME_SCHEMA,
          **GroupSupport::PAGINATION_PROPERTIES,
          filter: SchemaDefinition.string(min_length: 1, max_length: 100),
          ascending: SchemaDefinition::BOOLEAN,
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          requests: SchemaDefinition.array(items: SchemaDefinition::OBJECT),
          meta: SchemaDefinition::OBJECT,
        )

      def self.call(arguments:, request_context:)
        guardian = request_context.guardian
        group = GroupSupport.find_visible!({ "name" => arguments.fetch("name") }, guardian)
        offset = arguments.fetch("offset", 0)
        limit = arguments.fetch("limit", 50)
        result =
          GroupDirectoryQuery.request_page(
            group,
            guardian:,
            offset:,
            limit:,
            filter: arguments["filter"],
            ascending: arguments.fetch("ascending", true),
          )
        total = result.total

        ToolHelpers.text_and_structured(
          requests:
            result.requests.map do |request|
              {
                user_id: request.user_id,
                username: request.user.username,
                name: SiteSetting.enable_names? ? request.user.name : nil,
                reason: request.reason,
                requested_at: request.created_at.iso8601,
              }
            end,
          meta: {
            offset:,
            limit:,
            total:,
            has_more: offset + limit < total,
          },
        )
      end
    end

    class CreateGroup
      REQUIRED_SCOPES = [Scopes::GROUPS_WRITE].freeze
      # The MCP registry is built before app models are loadable, so these
      # mirror Group.visibility_levels, Group::ALIAS_LEVELS and
      # GroupUser.notification_levels. A spec guards them against drift.
      VISIBILITY_LEVELS = [0, 1, 2, 3, 4].freeze
      ALIAS_LEVELS = [0, 1, 2, 3, 4, 99].freeze
      NOTIFICATION_LEVELS = [0, 1, 2, 3, 4].freeze
      MAX_NAME_LENGTH = 100
      MAX_BIO_LENGTH = 3_000
      MAX_TEMPLATE_LENGTH = 1_000
      MAX_INITIAL_USERNAMES = 100
      SETTINGS_PROPERTIES = {
        full_name: SchemaDefinition.string(nullable: true, max_length: MAX_NAME_LENGTH),
        title: SchemaDefinition.string(nullable: true, max_length: MAX_NAME_LENGTH),
        bio_raw: SchemaDefinition.string(nullable: true, max_length: MAX_BIO_LENGTH),
        visibility_level: SchemaDefinition.integer(enum: VISIBILITY_LEVELS),
        members_visibility_level: SchemaDefinition.integer(enum: VISIBILITY_LEVELS),
        mentionable_level: SchemaDefinition.integer(enum: ALIAS_LEVELS),
        messageable_level: SchemaDefinition.integer(enum: ALIAS_LEVELS),
        default_notification_level: SchemaDefinition.integer(enum: NOTIFICATION_LEVELS),
        public_admission: SchemaDefinition::BOOLEAN,
        public_exit: SchemaDefinition::BOOLEAN,
        allow_membership_requests: SchemaDefinition::BOOLEAN,
        membership_request_template:
          SchemaDefinition.string(nullable: true, max_length: MAX_TEMPLATE_LENGTH),
        primary_group: SchemaDefinition::BOOLEAN,
        publish_read_state: SchemaDefinition::BOOLEAN,
        grant_trust_level: SchemaDefinition.integer(nullable: true, minimum: 0, maximum: 4),
        automatic_membership_email_domains:
          SchemaDefinition.string(nullable: true, max_length: 1_000),
        flair_icon: SchemaDefinition.string(nullable: true, max_length: 100),
        flair_bg_color: SchemaDefinition.string(nullable: true, max_length: 20),
        flair_color: SchemaDefinition.string(nullable: true, max_length: 20),
      }.freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[name],
          name: SchemaDefinition.string(min_length: 1, max_length: MAX_NAME_LENGTH),
          **SETTINGS_PROPERTIES,
          owner_usernames:
            SchemaDefinition.array(
              items: SchemaDefinition.string(min_length: 1, max_length: 60),
              max_items: MAX_INITIAL_USERNAMES,
            ),
          usernames:
            SchemaDefinition.array(
              items: SchemaDefinition.string(min_length: 1, max_length: 60),
              max_items: MAX_INITIAL_USERNAMES,
            ),
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          id: SchemaDefinition.integer,
          name: SchemaDefinition.string,
          full_name: SchemaDefinition.string(nullable: true),
        )

      def self.call(arguments:, request_context:)
        guardian = request_context.guardian
        created = nil
        message = nil

        Groups::Create.call(guardian:, params: arguments.symbolize_keys) do
          on_success { |group:| created = group }
          on_failed_policy(:can_create_group) { raise Discourse::InvalidAccess }
          on_failed_policy(:can_request_access) do
            message = I18n.t("groups.errors.cant_allow_membership_requests")
          end
          on_failed_contract { |contract| message = contract.errors.full_messages.to_sentence }
          on_model_errors(:group) { |group:| message = group.errors.full_messages.to_sentence }
        end

        if created.nil?
          raise ToolError, message.presence || I18n.t("mcp.errors.group_create_failed")
        end

        ToolHelpers.text_and_structured(
          id: created.id,
          name: created.name,
          full_name: created.full_name,
        )
      end
    end

    class UpdateGroup
      REQUIRED_SCOPES = [Scopes::GROUPS_WRITE].freeze
      MAX_NAME_LENGTH = CreateGroup::MAX_NAME_LENGTH
      MAX_BIO_LENGTH = CreateGroup::MAX_BIO_LENGTH
      MAX_TEMPLATE_LENGTH = CreateGroup::MAX_TEMPLATE_LENGTH
      NOTIFICATION_DEFAULT_PROPERTIES =
        GroupUpdater::NOTIFICATION_DEFAULT_LEVELS
          .each_with_object({}) do |level, schema|
            schema[:"#{level}_category_ids"] = SchemaDefinition.array(
              items: SchemaDefinition.integer(minimum: 1),
              max_items: 100,
            )
            schema[:"#{level}_tags"] = SchemaDefinition.array(
              items: SchemaDefinition.string(min_length: 1, max_length: 100),
              max_items: 100,
            )
          end
          .freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[group_id],
          group_id: GroupSupport::ID_SCHEMA,
          name: SchemaDefinition.string(min_length: 1, max_length: MAX_NAME_LENGTH),
          **CreateGroup::SETTINGS_PROPERTIES,
          **NOTIFICATION_DEFAULT_PROPERTIES,
          update_existing_users: SchemaDefinition::BOOLEAN,
        )
      OUTPUT_SCHEMA = SchemaDefinition.object(group: SchemaDefinition::OBJECT)

      def self.call(arguments:, request_context:)
        guardian = request_context.guardian
        group = GroupSupport.find_managed!(arguments.fetch("group_id"), guardian)
        attributes = arguments.slice(*GroupUpdater.permitted_names(guardian, group:))
        raise ToolError, I18n.t("mcp.errors.group_update_required") if attributes.empty?

        updated =
          GroupUpdater.update(
            guardian,
            group,
            attributes,
            update_existing_users: arguments["update_existing_users"],
          )
        if !updated
          raise ToolError,
                group.errors.full_messages.to_sentence.presence ||
                  I18n.t("mcp.errors.group_update_failed")
        end

        ToolHelpers.text_and_structured(
          group: GroupSupport.group_detail_json(group.reload, guardian),
        )
      rescue GroupUpdater::ExistingUsersConfirmationRequired => error
        raise ToolError,
              I18n.t("mcp.errors.group_update_existing_users_required", count: error.user_count)
      end
    end

    class DeleteGroup
      REQUIRED_SCOPES = [Scopes::GROUPS_WRITE].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          group_id: GroupSupport::ID_SCHEMA,
          expected_name:
            SchemaDefinition.string(min_length: 1, max_length: UpdateGroup::MAX_NAME_LENGTH),
          confirm: SchemaDefinition::BOOLEAN,
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          deleted: SchemaDefinition::BOOLEAN,
          group_id: SchemaDefinition.integer,
        )

      def self.call(arguments:, request_context:)
        guardian = request_context.guardian
        group = GroupSupport.find_managed!(arguments.fetch("group_id"), guardian)
        GroupDestroyer.ensure_allowed!(guardian, group)

        if arguments["confirm"] != true
          raise ToolError, I18n.t("mcp.errors.group_delete_confirmation_required")
        end
        group_id = group.id
        GroupDestroyer.destroy(guardian, group, expected_name: arguments.fetch("expected_name"))
        ToolHelpers.text_and_structured(deleted: true, group_id:)
      rescue GroupDestroyer::NameMismatch
        raise ToolError, I18n.t("mcp.errors.group_delete_name_mismatch")
      rescue GroupMutations::AutomaticGroup => error
        raise ToolError, error.message
      end
    end

    class ManageGroupMembers
      REQUIRED_SCOPES = [Scopes::GROUPS_WRITE].freeze
      ACTIONS = %w[add remove].freeze
      MAX_SELECTED_USERS = 100
      USER_SELECTOR_PROPERTIES = {
        usernames:
          SchemaDefinition.array(
            items: SchemaDefinition.string(min_length: 1, max_length: 60),
            min_items: 1,
            max_items: MAX_SELECTED_USERS,
          ),
        user_ids:
          SchemaDefinition.array(
            items: SchemaDefinition.integer(minimum: 1),
            min_items: 1,
            max_items: MAX_SELECTED_USERS,
          ),
        user_emails:
          SchemaDefinition.array(
            items: SchemaDefinition.string(format: "email", min_length: 3, max_length: 513),
            min_items: 1,
            max_items: MAX_SELECTED_USERS,
          ),
      }.freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[group_id action],
          group_id: GroupSupport::ID_SCHEMA,
          action: SchemaDefinition.string(enum: ACTIONS),
          **USER_SELECTOR_PROPERTIES,
          notify_users: SchemaDefinition::BOOLEAN,
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          action: SchemaDefinition.string,
          group_id: SchemaDefinition.integer,
          usernames: SchemaDefinition.array(items: SchemaDefinition.string),
          skipped_usernames: SchemaDefinition.array(items: SchemaDefinition.string),
          user_count: SchemaDefinition.integer,
        )

      def self.call(arguments:, request_context:)
        guardian = request_context.guardian
        group = GroupSupport.find_managed!(arguments.fetch("group_id"), guardian)
        selectors = GroupSupport.user_selectors!(arguments)
        action = arguments.fetch("action")

        result =
          if action == "add"
            GroupMemberAdder.add(
              guardian,
              group,
              notify_users: arguments["notify_users"],
              **selectors,
            )
          else
            GroupMemberRemover.remove(guardian, group, **selectors)
          end

        ToolHelpers.text_and_structured(
          action:,
          group_id: group.id,
          usernames: action == "add" ? result[:added_usernames] : result[:usernames],
          skipped_usernames: result[:skipped_usernames] || [],
          user_count: group.reload.user_count,
        )
      rescue GroupMemberAdder::EmailsNotAllowed,
             GroupMemberAdder::TooManyUsers,
             GroupMemberAdder::AlreadyMembers,
             GroupMutations::UnknownUsers => error
        raise ToolError, error.message
      end
    end

    class InviteGroupMembers
      REQUIRED_SCOPES = [Scopes::GROUPS_WRITE].freeze
      MAX_EMAILS = 50
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[group_id emails],
          group_id: GroupSupport::ID_SCHEMA,
          emails:
            SchemaDefinition.array(
              items: SchemaDefinition.string(format: "email", min_length: 3, max_length: 513),
              min_items: 1,
              max_items: MAX_EMAILS,
            ),
          skip_email: SchemaDefinition::BOOLEAN,
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          group_id: SchemaDefinition.integer,
          usernames: SchemaDefinition.array(items: SchemaDefinition.string),
          emails: SchemaDefinition.array(items: SchemaDefinition.string),
        )

      def self.call(arguments:, request_context:)
        guardian = request_context.guardian
        group = GroupSupport.find_managed!(arguments.fetch("group_id"), guardian)
        result =
          GroupMemberAdder.invite(
            guardian,
            group,
            emails: arguments.fetch("emails"),
            skip_email: arguments.fetch("skip_email", false),
          )

        ToolHelpers.text_and_structured(
          group_id: group.id,
          usernames: result[:usernames],
          emails: result[:emails],
        )
      rescue GroupMemberAdder::EmailsNotAllowed, GroupMemberAdder::AlreadyMembers => error
        raise ToolError, error.message
      end
    end

    class ManageGroupOwners
      REQUIRED_SCOPES = [Scopes::GROUPS_WRITE].freeze
      ACTIONS = %w[add remove].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[group_id action],
          group_id: GroupSupport::ID_SCHEMA,
          action: SchemaDefinition.string(enum: ACTIONS),
          **ManageGroupMembers::USER_SELECTOR_PROPERTIES,
          notify_users: SchemaDefinition::BOOLEAN,
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          action: SchemaDefinition.string,
          group_id: SchemaDefinition.integer,
          usernames: SchemaDefinition.array(items: SchemaDefinition.string),
        )

      def self.call(arguments:, request_context:)
        guardian = request_context.guardian
        group = GroupSupport.find_managed!(arguments.fetch("group_id"), guardian)
        selectors = GroupSupport.user_selectors!(arguments)
        action = arguments.fetch("action")

        result =
          if action == "add"
            GroupOwnerManager.add(
              guardian,
              group,
              notify_users: arguments.fetch("notify_users", false),
              **selectors,
            )
          else
            GroupOwnerManager.remove(guardian, group, **selectors)
          end

        ToolHelpers.text_and_structured(action:, group_id: group.id, usernames: result[:usernames])
      rescue GroupMutations::AutomaticGroup, GroupMutations::UnknownUsers => error
        raise ToolError, error.message
      end
    end

    class ManageGroupMembership
      REQUIRED_SCOPES = [Scopes::GROUPS_WRITE].freeze
      ACTIONS = %w[join leave request].freeze
      MAX_REASON_LENGTH = 1_000
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[group_id action],
          group_id: GroupSupport::ID_SCHEMA,
          action: SchemaDefinition.string(enum: ACTIONS),
          reason: SchemaDefinition.string(min_length: 1, max_length: MAX_REASON_LENGTH),
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          action: SchemaDefinition.string,
          group_id: SchemaDefinition.integer,
          changed: SchemaDefinition::BOOLEAN,
          member: SchemaDefinition::BOOLEAN,
          topic_id: SchemaDefinition.integer(nullable: true),
        )

      def self.call(arguments:, request_context:)
        guardian = request_context.guardian
        group = GroupSupport.find_managed!(arguments.fetch("group_id"), guardian)
        action = arguments.fetch("action")
        topic_id = nil

        changed =
          case action
          when "join"
            GroupSelfMembership.join(guardian, group)
          when "leave"
            GroupSelfMembership.leave(guardian, group)
          else
            reason = arguments["reason"].to_s.strip
            raise ToolError, I18n.t("mcp.errors.group_request_reason_required") if reason.blank?

            topic_id = GroupMembershipRequester.request(guardian, group, reason).topic_id
            true
          end

        ToolHelpers.text_and_structured(
          action:,
          group_id: group.id,
          changed:,
          member: group.users.exists?(id: request_context.user_id),
          topic_id:,
        )
      rescue GroupMembershipRequester::AlreadyRequested => error
        raise ToolError, error.message
      end
    end

    class HandleGroupMembershipRequest
      REQUIRED_SCOPES = [Scopes::GROUPS_WRITE].freeze
      ACTIONS = %w[approve deny].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          group_id: GroupSupport::ID_SCHEMA,
          username: SchemaDefinition.string(min_length: 1, max_length: 60),
          action: SchemaDefinition.string(enum: ACTIONS),
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          group_id: SchemaDefinition.integer,
          username: SchemaDefinition.string,
          action: SchemaDefinition.string,
          accepted: SchemaDefinition::BOOLEAN,
        )

      def self.call(arguments:, request_context:)
        guardian = request_context.guardian
        group = GroupSupport.find_managed!(arguments.fetch("group_id"), guardian)
        guardian.ensure_can_edit!(group)

        user = User.find_by_username(arguments.fetch("username"))
        raise ToolError, I18n.t("mcp.errors.user_not_found") if user.blank?

        action = arguments.fetch("action")
        accepted = action == "approve"
        GroupMembershipRequestHandler.handle(
          guardian,
          group,
          user,
          accept: accepted,
          require_request: true,
        )

        ToolHelpers.text_and_structured(
          group_id: group.id,
          username: user.username,
          action:,
          accepted:,
        )
      rescue GroupMembershipRequestHandler::RequestNotFound
        raise ToolError, I18n.t("mcp.errors.group_membership_request_not_found")
      end
    end

    class ListGroupPosts
      REQUIRED_SCOPES = [Scopes::GROUPS_READ].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[name],
          name: GroupSupport::NAME_SCHEMA,
          before_post_id: SchemaDefinition.integer(minimum: 1),
          before: SchemaDefinition.string(format: "date-time"),
          category_id: SchemaDefinition.integer(minimum: 1),
          limit: SchemaDefinition.integer(minimum: 1, maximum: 20),
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          posts: SchemaDefinition.array(items: SchemaDefinition::OBJECT),
          meta: SchemaDefinition::OBJECT,
        )

      def self.call(arguments:, request_context:)
        if arguments["before_post_id"].present? && arguments["before"].present?
          raise ToolError, I18n.t("mcp.errors.group_post_single_cursor")
        end

        guardian = request_context.guardian
        group = GroupSupport.find_visible!({ "name" => arguments.fetch("name") }, guardian)
        limit = arguments.fetch("limit", 20)
        filters = {
          before_post_id: arguments["before_post_id"],
          before: arguments["before"],
          category_id: arguments["category_id"],
        }.compact
        page = group.posts_page(guardian, filters, limit:)
        posts = page.posts
        has_more = page.has_more

        ToolHelpers.text_and_structured(
          posts:
            posts.map do |post|
              ToolHelpers.evidence_post_json(
                post,
                excerpt: ToolHelpers.post_excerpt(post, guardian),
              )
            end,
          meta: {
            limit:,
            has_more:,
            next_before_post_id: has_more ? posts.last&.id : nil,
          },
        )
      end
    end
  end
end
