# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ListTagGroups < McpTool
        prepend PrivateConversationOnly

        MCP_IDENTIFIER = "discourse_list_tag_groups"

        def self.signature
          {
            name: name,
            description:
              "Lists tag groups with their tags, parent tag, one-per-topic rule and group permissions, ordered by name. Staff only.",
            json_schema: mcp_json_schema,
          }
        end

        def self.available_for_context?(context)
          !!context&.user&.staff?
        end

        def invoke
          arguments = mcp_arguments
          # only the requester can authorize this, never the bot's own account
          mcp_operation.list!(
            guardian: Guardian.new(context.user),
            limit: arguments["limit"],
            offset: arguments["offset"],
          )
        rescue Discourse::InvalidAccess
          error_response(I18n.t("discourse_ai.ai_bot.tag_groups.errors.not_allowed"))
        rescue DiscourseMcp::ToolError => e
          error_response(e.message)
        end
      end
    end
  end
end
