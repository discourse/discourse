# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class DeleteGroup < GroupWriteTool
        MCP_IDENTIFIER = "discourse_delete_group"

        def self.signature
          {
            name: name,
            description:
              "Permanently deletes a non-automatic group. Needs an administrator's approval. Administrators only.",
            json_schema: mcp_json_schema(without: %w[confirm expected_name]),
          }
        end

        def self.authorized_guardian?(guardian)
          guardian.is_admin?
        end

        def self.reviewable_by_moderator?
          false
        end

        protected

        def description_args
          { group_id: parameters[:group_id] }
        end

        private

        def perform(arguments, guardian)
          mcp_operation.delete!(arguments, guardian:, require_confirmation: false)
        end
      end
    end
  end
end
