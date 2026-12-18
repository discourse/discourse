# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ListGroupMembershipRequests < McpTool
        MCP_IDENTIFIER = "discourse_list_group_membership_requests"

        def self.signature
          {
            name: name,
            description:
              "Lists the pending requests to join a group, by the group's name, with each requester's username and reason. Only people who can manage the group, such as its owners and admins, can see them. Page with offset and limit.",
            json_schema: mcp_json_schema,
          }
        end

        # requesters' names and reasons must not reach people who can't manage the group
        def self.available_for_context?(context)
          McpAppSetup.private_conversation?(context)
        end

        def invoke
          if !self.class.available_for_context?(context)
            return(
              error_response(
                I18n.t(
                  "discourse_ai.ai_bot.list_group_membership_requests.errors.private_conversation_required",
                ),
              )
            )
          end

          # only the requester can authorize this, never the bot's own account
          mcp_operation.list!(mcp_arguments, guardian: Guardian.new(context.user))
        rescue Discourse::InvalidAccess
          error_response(
            I18n.t("discourse_ai.ai_bot.list_group_membership_requests.errors.not_allowed"),
          )
        rescue DiscourseMcp::ToolError => e
          error_response(e.message)
        end

        protected

        def description_args
          { name: parameters[:name] }
        end
      end
    end
  end
end
