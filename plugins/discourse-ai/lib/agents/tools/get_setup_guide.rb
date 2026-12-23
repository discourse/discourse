# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class GetSetupGuide < McpTool
        prepend PrivateConversationOnly

        MCP_IDENTIFIER = "discourse_get_setup_guide"

        def self.signature
          {
            name: name,
            description:
              "Returns the guide for helping an administrator set up or reconfigure this community, with a snapshot of its settings, default theme, color palettes, categories and seeded topics, and the tools you can use. Call it before making setup changes and follow it. Administrators only.",
          }
        end

        def self.available_for_context?(context)
          !!context&.user&.admin? && mcp_tool.available?
        end

        def invoke
          # only the requester can authorize this, never the bot's own account.
          # MCP limits parts of the snapshot by OAuth scope; an admin can read all of them.
          result =
            mcp_operation.read!(
              guardian: Guardian.new(context.user),
              themes: true,
              categories: true,
              topics: true,
            )
          result[:site][:tools] = agent_tool_names
          result
        rescue Discourse::InvalidAccess
          error_response(I18n.t("discourse_ai.ai_bot.get_setup_guide.errors.not_allowed"))
        end

        private

        def agent_tool_names
          return [] if !agent

          agent.runtime_tools(llm:, context:).map { |tool| tool.signature[:name] }
        end
      end
    end
  end
end
