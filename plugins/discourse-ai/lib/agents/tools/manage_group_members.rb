# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ManageGroupMembers < GroupWriteTool
        MCP_IDENTIFIER = "discourse_manage_group_members"

        def self.signature
          {
            name: name,
            description:
              "Adds or removes members from a custom group by usernames or user_ids. Needs approval from an administrator or staff group owner.",
            json_schema: mcp_json_schema(without: %w[user_emails]),
          }
        end

        protected

        def description_args
          { action: parameters[:action], group_id: parameters[:group_id] }
        end

        private

        def perform(arguments, guardian)
          mcp_operation.manage!(arguments, guardian:)
        end
      end
    end
  end
end
