# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ListWebhooks < McpTool
        prepend PrivateConversationOnly

        MCP_IDENTIFIER = "discourse_list_webhooks"

        def self.signature
          {
            name: name,
            description:
              "Lists this site's webhooks with their destination origin, events, filters and last delivery status, never their secrets. Set include_catalog to also get the event types. Administrators only.",
            json_schema: mcp_json_schema,
          }
        end

        def self.available_for_context?(context)
          !!context&.user&.admin?
        end

        def invoke
          # only the requester can authorize this, never the bot's own account
          mcp_operation.list!(mcp_arguments, guardian: Guardian.new(context.user))
        rescue Discourse::InvalidAccess
          error_response(I18n.t("discourse_ai.ai_bot.webhooks.errors.not_allowed"))
        rescue DiscourseMcp::ToolError => e
          error_response(e.message)
        end
      end
    end
  end
end
