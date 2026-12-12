# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class GroupAdministrationTool < RequesterOwnedWriteTool
        UnapprovedPrivilegedMembership = Class.new(StandardError)

        def validation_error
          if (error = super)
            return error
          end

          args = schema_arguments!
          if args["usernames"].present? || args["user_emails"].present?
            capture_group_user_ids!(args)
          end
          nil
        rescue Discourse::NotFound
          error_response(I18n.t("mcp.errors.group_not_found"))
        rescue Discourse::InvalidAccess
          error_response(I18n.t("invalid_access"))
        rescue GroupMutations::UnknownUsers
          error_response(I18n.t("discourse_ai.ai_bot.community_tools.invalid_group_members"))
        rescue Discourse::InvalidParameters, GroupMutations::InvalidSelectors
          error_response(I18n.t("discourse_ai.ai_bot.community_tools.invalid_group_arguments"))
        end

        def parameters_for_approval
          return super unless @approval_group_user_ids

          super.merge(approval_group_user_ids: @approval_group_user_ids)
        end

        private

        def administer_groups
          guardian = requester_guardian!
          args =
            schema_arguments!(
              if context.reviewable_id
                parameters.except(
                  :approval_group_request_id,
                  :approval_group_user_ids,
                  :approval_user_id,
                )
              else
                parameters
              end,
            )
          yield guardian, args
        rescue UnapprovedPrivilegedMembership
          error_response(
            I18n.t("discourse_ai.ai_bot.community_tools.group_member_approval_required"),
          )
        rescue RequesterConversationRequired
          private_write_error
        rescue Discourse::NotFound
          error_response(I18n.t("mcp.errors.group_not_found"))
        rescue Discourse::InvalidAccess
          error_response(I18n.t("invalid_access"))
        rescue Discourse::InvalidParameters, GroupMutations::InvalidSelectors
          error_response(I18n.t("discourse_ai.ai_bot.community_tools.invalid_group_arguments"))
        end

        def visible_group!(guardian, id)
          GroupDirectoryQuery.find_visible(guardian, id:) or raise Discourse::NotFound
        end

        def adding_member_requires_approval?(action)
          return false unless parameters[:action] == action

          guardian = requester_guardian!
          group = visible_group!(guardian, Discourse::Utils.exact_integer(parameters[:group_id]))
          guardian.can_edit?(group) && GroupMutations.grants_privileges?(group)
        rescue Discourse::InvalidAccess, Discourse::NotFound
          false
        end

        def ensure_group_addition_approved!(group)
          return if context.reviewable_id || !GroupMutations.grants_privileges?(group)

          raise UnapprovedPrivilegedMembership
        end

        def approved_selectors!(args, guardian:)
          selectors = selectors!(args)
          return selectors if !context.reviewable_id || selectors.key?(:user_ids)

          guardian.ensure_can_see_emails! if selectors.key?(:user_emails)
          ids = parameters[:approval_group_user_ids]
          raise GroupMutations::UnknownUsers, [] if ids.blank?

          { user_ids: ids, require_all: true }
        end

        def capture_group_user_ids!(args)
          guardian = requester_guardian!
          group = visible_group!(guardian, args.fetch("group_id"))
          guardian.ensure_can_edit!(group)
          @approval_group_user_ids =
            GroupMutations.resolve_users(guardian:, **selectors!(args)).distinct.pluck(:id)
        end

        def selectors!(args)
          GroupMutations.require_tool_selectors!(
            usernames: args["usernames"],
            user_ids: args["user_ids"],
            user_emails: args["user_emails"],
            limit: DiscourseMcp::Tools::ManageGroupMembers::MAX_SELECTED_USERS,
          )
        end
      end
    end
  end
end
