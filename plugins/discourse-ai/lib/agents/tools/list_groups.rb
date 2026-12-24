# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ListGroups < McpTool
        include ForumRead

        MCP_IDENTIFIER = "discourse_list_groups"

        def self.signature
          {
            name: name,
            description:
              "Lists the site's groups with their names, member counts and how people can join. Filter by name, by a member's username or by type, and page from 0.",
            json_schema: mcp_json_schema,
          }
        end

        def self.accepted_options
          [option(:read_private, type: :boolean, default: false)]
        end

        def invoke
          mcp_operation.list!(mcp_arguments, guardian: forum_guardian)
        rescue Discourse::InvalidAccess
          error_response(I18n.t("discourse_ai.ai_bot.groups.errors.not_allowed"))
        rescue DiscourseMcp::ToolError => e
          error_response(e.message)
        end
      end
    end
  end
end
