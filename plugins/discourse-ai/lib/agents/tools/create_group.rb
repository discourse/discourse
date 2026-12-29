# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class CreateGroup < GroupWriteTool
        MCP_IDENTIFIER = "discourse_create_group"

        def self.signature
          {
            name: name,
            description:
              "Creates a custom group with optional settings, owners, and initial members. Needs an administrator's approval. Administrators only.",
            json_schema: mcp_json_schema,
          }
        end

        def self.authorized_guardian?(guardian)
          guardian.can_create_group?
        end

        def self.reviewable_by_moderator?
          false
        end

        protected

        def description_args
          { name: parameters[:name] }
        end

        private

        def perform(arguments, guardian)
          mcp_operation.create!(arguments, guardian:)
        end
      end
    end
  end
end
