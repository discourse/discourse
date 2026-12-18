# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class GetCurrentUser < McpTool
        MCP_IDENTIFIER = "discourse_current_user_get"

        def self.signature
          {
            name: name,
            description:
              "Returns the person you are helping: their user ID, username, name, trust level and whether they are an admin or moderator.",
          }
        end

        def self.available_for_context?(context)
          !!context&.user
        end

        def invoke
          # the requester, never the bot's own account
          result = mcp_operation.read!(user: context.user)
          # a reply can be read by others, so follow the site's choice to hide names
          result[:name] = nil if !SiteSetting.enable_names?
          result
        rescue Discourse::InvalidAccess
          error_response(I18n.t("discourse_ai.ai_bot.get_current_user.errors.not_allowed"))
        end
      end
    end
  end
end
