# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ListAuthoringGuides < McpTool
        prepend PrivateConversationOnly

        MCP_IDENTIFIER = "discourse_list_authoring_guides"

        def self.signature
          {
            name: name,
            description:
              "Lists this site's authoring skills and developer guides with their paths. Before you write themes, styles, JavaScript or other site code, find the relevant guides here and read them with #{ReadAuthoringGuide.name}. Administrators only.",
          }
        end

        def self.available_for_context?(context)
          !!context&.user&.admin? && mcp_tool.available?
        end

        def invoke
          # only the requester can authorize this, never the bot's own account
          mcp_operation.list!(guardian: Guardian.new(context.user))
        rescue Discourse::InvalidAccess
          error_response(I18n.t("discourse_ai.ai_bot.authoring_guides.errors.not_allowed"))
        end
      end
    end
  end
end
