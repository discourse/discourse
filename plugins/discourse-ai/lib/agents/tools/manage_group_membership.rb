# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ManageGroupMembership < McpTool
        prepend PrivateConversationOnly

        MCP_IDENTIFIER = "discourse_manage_group_membership"

        def self.signature
          {
            name: name,
            description:
              "Joins a public group, leaves a group that allows exit, or requests membership in a group as the requester. Private conversations only.",
            json_schema: mcp_json_schema,
          }
        end

        def self.available_for_context?(context)
          !!context&.user
        end

        def invoke
          mcp_operation.manage!(mcp_arguments, guardian: context.user.guardian)
        rescue Discourse::InvalidAccess, Discourse::NotLoggedIn
          error_response(I18n.t("discourse_ai.ai_bot.groups.errors.write_not_allowed"))
        rescue DiscourseMcp::ToolError, RateLimiter::LimitExceeded => e
          error_response(e.message)
        end

        protected

        def description_args
          { action: parameters[:action], group_id: parameters[:group_id] }
        end
      end
    end
  end
end
