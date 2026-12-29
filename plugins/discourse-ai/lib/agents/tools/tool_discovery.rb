# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ToolDiscovery < Tool
        def self.name
          "tool_discovery"
        end

        def self.custom_system_message
          <<~TEXT.strip
            Before a lookup, decide which source has the answer. For questions about an external product, check the deferred tool names for a tool for that product and load it by exact name before searching. If no name fits, search tool_discovery for the product or action. Use forum search for forum content and uploaded-document search for agent documents. For a specific documentation URL, prefer a matching fetch tool.
            Start with one targeted lookup. Use its result to decide whether you need another, and stop when you have the information. Batch lookups for separate facts when they are independent. When the conversation already has the answer, reply without another lookup.
          TEXT
        end

        def self.signature
          {
            name:,
            description:
              "Find tools for this reply. Call tools already in your tool list directly. An exact name returns 'available' if the tool is already active or 'loaded' if it was just added. Describe the action to get candidate names. Call candidates marked available directly. Load other candidates by exact name before calling them. Batch independent queries.",
            parameters: [
              {
                name: "queries",
                type: "array",
                item_type: "string",
                required: true,
                description: "Up to six exact names or short searches, one per desired action.",
              },
            ],
          }
        end

        def invoke
          context.tool_discovery&.lookup(parameters[:queries]) ||
            error_response("Tool discovery is unavailable for this reply.")
        end
      end
    end
  end
end
