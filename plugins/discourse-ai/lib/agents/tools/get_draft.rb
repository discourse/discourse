# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class GetDraft < McpTool
        MCP_IDENTIFIER = "discourse_get_draft"

        def self.signature
          {
            name: name,
            description:
              "Reads one of the requester's own saved drafts by its draft key, such as new_topic or topic_123, with its title, text, category, tags and action. Drafts of private messages are not available.",
            json_schema: mcp_json_schema,
          }
        end

        # drafts are personal, so other readers of the conversation must not see them
        def self.available_for_context?(context)
          McpAppSetup.private_conversation?(context)
        end

        def invoke
          if !self.class.available_for_context?(context)
            return(
              error_response(
                I18n.t("discourse_ai.ai_bot.get_draft.errors.private_conversation_required"),
              )
            )
          end

          arguments = mcp_arguments
          draft_key = arguments.fetch("draft_key")
          # with no draft there is nothing to refuse, so a topic key can't reveal whether it is a PM
          if !Draft.exists?(user_id: context.user.id, draft_key:)
            return { draft_key:, found: false }
          end

          # private message reads need their own decision
          mcp_operation.read!(arguments, user: context.user) do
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
