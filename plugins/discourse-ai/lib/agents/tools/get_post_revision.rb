# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class GetPostRevision < McpTool
        prepend PrivateConversationOnly

        MCP_IDENTIFIER = "discourse_get_post_revision"

        def self.signature
          {
            name: name,
            description:
              "Reads one revision of a post by post ID, showing what changed. revision is the revision number, or latest. Posts in private messages are not available.",
            json_schema: mcp_json_schema,
          }
        end

        def self.available_for_context?(context)
          !!context&.user && Guardian.new(context.user).can_see_review_queue?
        end

        def invoke
          arguments = mcp_arguments
          # only the requester can authorize this, never the bot's own account
          # private message reads need their own decision, so the agent leaves them out
          mcp_operation.read!(
            arguments.fetch("post_id"),
            guardian: Guardian.new(context.user),
            private_messages: false,
            revision: arguments["revision"],
          )
        rescue Discourse::InvalidAccess
          error_response(I18n.t("discourse_ai.ai_bot.review_queue.errors.not_allowed"))
        rescue DiscourseMcp::ToolError => e
          error_response(e.message)
        end

        protected

        def description_args
          { post_id: parameters[:post_id] }
        end
      end
    end
  end
end
