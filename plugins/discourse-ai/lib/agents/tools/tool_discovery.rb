# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ToolDiscovery < Tool
        def self.name
          "tool_discovery"
        end

        def self.signature
          {
            name:,
            description:
              "Find the tools available to this agent. If you need a tool that is not already listed, search for it before answering. Use exact tool names to load them for this reply, or describe the desired actions to get matching names. Batch independent queries. If candidates are returned, call again with their exact names. A loaded tool can be called in the next model response.",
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
