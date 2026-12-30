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
          arguments = mcp_arguments
          draft_key = arguments.fetch("draft_key")
          # with no draft there is nothing to refuse, so a topic key can't reveal whether it is a PM
          if !Draft.exists?(user_id: context.user.id, draft_key:)
            return { draft_key:, deleted: true }
          end

          mcp_operation.delete!(arguments, user: context.user) do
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
