# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class UpdateGroup < GroupWriteTool
        MCP_IDENTIFIER = "discourse_update_group"

        def self.signature
          {
            name: name,
            description:
              "Updates supplied settings on a group. Needs approval from an administrator or staff group owner.",
            json_schema: mcp_json_schema,
          }
        end

        protected

        def description_args
          { group_id: parameters[:group_id] }
        end

        private

        def perform(arguments, guardian)
          mcp_operation.update!(arguments, guardian:)
        end
      end
    end
  end
end
