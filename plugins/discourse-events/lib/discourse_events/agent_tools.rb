# frozen_string_literal: true

module DiscourseEvents
  module AgentTools
    class ListEvents < DiscourseAi::Agents::Tools::McpTool
      include DiscourseAi::Agents::Tools::ForumRead

      MCP_IDENTIFIER = "discourse_calendar_event_list"

      def self.signature
        {
          name: name,
          description:
            "Lists upcoming and ongoing events, soonest first, with each event's name, start and end time, status and post. Events in private messages are not included.",
          json_schema: mcp_json_schema,
        }
      end

      def self.accepted_options
        [option(:read_private, type: :boolean, default: false)]
      end

      def self.available_for_context?(_context)
        mcp_tool.available?
      end

      def invoke
        # agent private message reads need their own decision
        mcp_operation.list!(mcp_arguments, guardian: forum_guardian, private_messages: false)
      rescue DiscourseMcp::ToolError => e
        error_response(e.message)
      end
    end
  end
end
