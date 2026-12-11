# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class GroupAdministrationTool < RequesterOwnedWriteTool
        def validation_error
          if (error = super)
            return error
          end

          schema_arguments!
          nil
        rescue Discourse::InvalidParameters
          error_response(I18n.t("discourse_ai.ai_bot.community_tools.invalid_group_arguments"))
        end

        private

        def administer_groups
          yield requester_guardian!, schema_arguments!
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
