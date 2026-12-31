# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class SaveDraft < McpTool
        prepend PrivateConversationOnly

        MCP_IDENTIFIER = "discourse_save_draft"

        def self.signature
          schema = mcp_json_schema
          schema["properties"]["action"]["enum"] = schema.dig("properties", "action", "enum") -
            %w[privateMessage]
          schema["properties"]["sequence"]&.delete("default")
          {
            name: name,
            description:
              "Saves one of the requester's own drafts under a draft key, such as new_topic or topic_123. Omit sequence only when creating a new draft; pass the current sequence to replace an existing draft. Drafts of personal messages are not supported.",
            json_schema: schema,
          }
        end

        def invoke
          mcp_operation.save!(
            mcp_arguments,
            user: context.user,
            topic_not_found_error:
              I18n.t("discourse_ai.ai_bot.save_draft.errors.topic_not_accessible"),
            require_sequence_to_overwrite: true,
          ) do
            raise DiscourseMcp::ToolError,
                  I18n.t("discourse_ai.ai_bot.get_draft.errors.private_message_draft")
          end
        rescue DiscourseMcp::ToolError => e
          error_response(e.message)
        end

        protected

        def description_args
          { draft_key: parameters[:draft_key] }
        end
      end
    end
  end
end
