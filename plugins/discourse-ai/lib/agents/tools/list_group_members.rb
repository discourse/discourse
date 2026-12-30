# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ListGroupMembers < McpTool
        include ForumRead

        MCP_IDENTIFIER = "discourse_list_group_members"

        def self.signature
          {
            name: name,
            description:
              "Lists the members of a group by the group's name, with whether each is an owner and when they joined. Page with offset and limit.",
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

        protected

        def description_args
          { name: parameters[:name] }
        end
      end
    end
  end
end
