# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class DeleteDraft < McpTool
        prepend PrivateConversationOnly

        MCP_IDENTIFIER = "discourse_delete_draft"

        def self.signature
          {
            name: name,
            description:
              "Deletes one of the requester's own drafts at its current sequence. Drafts of personal messages are not supported.",
            json_schema: mcp_json_schema,
          }
        end

        def invoke
          mcp_operation.delete!(mcp_arguments, user: context.user) do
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
