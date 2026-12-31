# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class SetPostDeleted < McpTool
        MCP_IDENTIFIER = "discourse_post_set_deleted"

        def self.signature
          {
            name: name,
            description:
              "Deletes or recovers a post owned by the requester in a non-PM topic. Personal messages are not supported.",
            json_schema: mcp_json_schema,
          }
        end

        def invoke
          if !context.user&.human?
            return error_response(I18n.t("discourse_ai.ai_bot.topic_writes.errors.not_allowed"))
          end

          mcp_operation.set!(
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
          { post_id: parameters[:post_id], deleted: parameters[:deleted] }
        end
      end
    end
  end
end
