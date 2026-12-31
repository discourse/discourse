# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class UploadFile < McpTool
        prepend PrivateConversationOnly

        MCP_IDENTIFIER = "discourse_upload_file"

        def self.signature
          {
            name: name,
            description:
              "Uploads an image or file for the requester from base64 data or an HTTP(S) URL for composer, avatar, profile_background, or card_background use.",
            json_schema: mcp_json_schema(without: [:user_id]),
          }
        end

        def invoke
          mcp_operation.upload!(mcp_arguments, user: context.user)
        rescue DiscourseMcp::ToolError, RateLimiter::LimitExceeded => e
          error_response(e.message)
        rescue Discourse::InvalidAccess
          error_response(I18n.t("discourse_ai.ai_bot.personal_writes.errors.not_allowed"))
        end

        protected

        def description_args
          { upload_type: parameters[:upload_type] }
        end
      end
    end
  end
end
