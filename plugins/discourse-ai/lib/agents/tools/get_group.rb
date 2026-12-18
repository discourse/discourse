# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class GetGroup < McpTool
        include ForumRead

        MCP_IDENTIFIER = "discourse_get_group"

        def self.signature
          {
            name: name,
            description:
              "Reads one group by ID or name: its title, description, member count and membership settings.",
            json_schema: mcp_json_schema,
          }
        end

        def self.accepted_options
          [option(:read_private, type: :boolean, default: false)]
        end

        def invoke
          mcp_operation.read!(mcp_arguments, guardian: forum_guardian)
        rescue Discourse::InvalidAccess
          error_response(I18n.t("discourse_ai.ai_bot.groups.errors.not_allowed"))
        rescue DiscourseMcp::ToolError => e
          error_response(e.message)
        end
      end
    end
  end
end
