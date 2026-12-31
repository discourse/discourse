# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class UpdateTopic < McpTool
        MCP_IDENTIFIER = "discourse_update_topic"

        def self.signature
          {
            name: name,
            description:
              "Updates a non-PM topic's title, category, tags, or featured link as the requester. Omit unchanged fields. Personal messages are not supported.",
            json_schema: mcp_json_schema,
          }
        end

        def invoke
          if !context.user&.human?
            return error_response(I18n.t("discourse_ai.ai_bot.topic_writes.errors.not_allowed"))
          end

          mcp_operation.update!(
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
