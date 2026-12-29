# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class HandleGroupMembershipRequest < GroupWriteTool
        MCP_IDENTIFIER = "discourse_handle_group_membership_request"

        def self.signature
          {
            name: name,
            description:
              "Approves or denies a pending membership request for a group. Needs approval from an administrator or staff group owner.",
            json_schema: mcp_json_schema,
          }
        end

        protected

        def description_args
          {
            action: parameters[:action],
            username: parameters[:username],
            group_id: parameters[:group_id],
          }
        end

        private

        def perform(arguments, guardian)
          mcp_operation.handle!(arguments, guardian:)
        end
      end
    end
  end
end
