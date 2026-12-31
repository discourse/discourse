# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class InviteGroupMembers < GroupWriteTool
        MCP_IDENTIFIER = "discourse_invite_group_members"

        def self.signature
          {
            name: name,
            description:
              "Adds existing users or invites new email addresses to a custom group. Needs an administrator's approval.",
            json_schema: mcp_json_schema,
          }
        end

        def self.authorized_guardian?(guardian)
          guardian.can_see_emails? && super
        end

        # Email addresses are admin-only PII.
        def self.reviewable_by_moderator?
          false
        end

        protected

        def description_args
          { group_id: parameters[:group_id] }
        end

        private

        def perform(arguments, guardian)
          mcp_operation.invite!(arguments, guardian:)
        end
      end
    end
  end
end
