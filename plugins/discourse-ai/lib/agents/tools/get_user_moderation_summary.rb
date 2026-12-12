# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class GetUserModerationSummary < ModerationReadTool
        def self.accepted_options
          []
        end

        def self.name
          "discourse_get_user_moderation_summary"
        end

        def self.translation_key
          "get_user_moderation_summary"
        end

        def self.signature
          signature_with_schema(
            description: "Get staff-visible moderation counts for one user.",
            parameters: [
              { name: "username", description: "Exact username", type: "string", required: true },
            ],
          )
        end

        def invoke
          guardian = moderation_guardian!
          guardian.ensure_is_staff!
          username = parameters[:username]
          user = User.find_by_username(username) if username.is_a?(String) &&
            username.length.between?(1, 60)
          return error_response(I18n.t("mcp.errors.user_not_found")) unless user

          guardian.ensure_can_see_staff_info!(user)
          user.moderation_summary
        rescue Discourse::InvalidAccess
          not_allowed
        end
      end
    end
  end
end
