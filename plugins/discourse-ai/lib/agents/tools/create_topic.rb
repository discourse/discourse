# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class CreateTopic < McpTool
        MCP_IDENTIFIER = "discourse_create_topic"

        def self.signature
          schema = mcp_json_schema
          schema["properties"].delete("author_username")
          {
            name: name,
            description:
              "Creates a topic (not a personal message) as the requester. When the site holds the topic for review, queued is true and the IDs are null. Do not submit a queued topic again.",
            json_schema: schema,
          }
        end

        def invoke
          if !context.user&.human?
            return error_response(I18n.t("discourse_ai.ai_bot.topic_writes.errors.not_allowed"))
          end

          mcp_operation.create!(mcp_arguments, guardian: context.user.guardian)
        rescue Discourse::InvalidAccess
          error_response(I18n.t("discourse_ai.ai_bot.topic_writes.errors.not_allowed"))
        rescue RateLimiter::LimitExceeded => e
          error_response(e.description)
        rescue Discourse::InvalidParameters, DiscourseMcp::ToolError => e
          error_response(e.message)
        end

        protected

        def description_args
          { title: parameters[:title] }
        end
      end
    end
  end
end
