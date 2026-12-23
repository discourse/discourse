# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class GetUserModerationSummary < McpTool
        prepend PrivateConversationOnly

        MCP_IDENTIFIER = "discourse_get_user_moderation_summary"

        def self.signature
          {
            name: name,
            description:
              "Reads a user's moderation history by username: deleted and rejected posts, flags received and given, silencings, suspensions and warnings. Staff only.",
            json_schema: mcp_json_schema,
          }
        end

        def self.available_for_context?(context)
          !!context&.user&.staff?
        end

        def invoke
          # only the requester can authorize this, never the bot's own account
          mcp_operation.read!(mcp_arguments.fetch("username"), guardian: Guardian.new(context.user))
        rescue Discourse::InvalidAccess
          error_response(I18n.t("discourse_ai.ai_bot.review_queue.errors.not_allowed"))
        rescue DiscourseMcp::ToolError => e
          error_response(e.message)
        end

        protected

        def description_args
          { username: parameters[:username] }
        end
      end
    end
  end
end
