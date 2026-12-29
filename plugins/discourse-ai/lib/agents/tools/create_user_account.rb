# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class CreateUserAccount < McpWriteTool
        MCP_IDENTIFIER = "discourse_create_user"
        REDACTED_PARAMETERS = %w[password invite_code].freeze

        def self.signature
          {
            name: name,
            description:
              "Creates a user account as an administrator. Needs an administrator's approval. Registrations must be open. Supply the site's invite code if required and required user fields keyed by field ID. Administrators only.",
            json_schema: mcp_json_schema,
          }
        end

        def self.authorized_guardian?(guardian)
          guardian.is_admin?
        end

        # Account creation carries credentials and email addresses.
        def self.reviewable_by_moderator?
          false
        end

        def approval_parameters
          super.map do |param|
            if REDACTED_PARAMETERS.include?(param[:label])
              { label: param[:label], value: "[FILTERED]" }
            else
              param
            end
          end
        end

        protected

        def description_args
          { username: parameters[:username] }
        end

        private

        def perform(arguments, guardian)
          mcp_operation.create!(arguments, guardian:)
        end

        def not_allowed_message
          I18n.t("discourse_ai.ai_bot.create_user_account.errors.not_allowed")
        end
      end
    end
  end
end
