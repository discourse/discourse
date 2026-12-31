# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class CreatePost < McpTool
        MCP_IDENTIFIER = "discourse_create_post"

        def self.signature
          schema = mcp_json_schema
          schema["properties"].delete("author_username")
          {
            name: name,
            description:
              "Creates a reply in a non-PM topic as the requester. Personal messages are not supported. When the site holds the reply for review, queued is true and the post ID is null.",
            json_schema: schema,
          }
        end

        def invoke
          if !context.user&.human?
            return error_response(I18n.t("discourse_ai.ai_bot.topic_writes.errors.not_allowed"))
          end

          mcp_operation.reply!(
            mcp_arguments,
            guardian: context.user.guardian,
            private_messages: false,
          )
        rescue Discourse::InvalidAccess
          error_response(I18n.t("discourse_ai.ai_bot.topic_writes.errors.not_allowed"))
        rescue RateLimiter::LimitExceeded => e
          error_response(e.description)
        rescue Discourse::InvalidParameters, DiscourseMcp::ToolError => e
          error_response(e.message)
        end

        protected

        def description_args
          { topic_id: parameters[:topic_id] }
        end
      end
    end
  end
end
