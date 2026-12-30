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
          {
            name: name,
            description:
              "Saves one of the requester's own drafts under a draft key, such as new_topic or topic_123. Drafts of personal messages are not supported.",
            json_schema: schema,
          }
        end

        def invoke
          arguments = mcp_arguments
          draft_key = arguments.fetch("draft_key")
          if (match = draft_key.match(/\Atopic_(\d+)\z/))
            topic = Topic.find_by(id: match[1].to_i)
            if topic.nil? || !context.user.guardian.can_see?(topic)
              return(
                error_response(I18n.t("discourse_ai.ai_bot.save_draft.errors.topic_not_accessible"))
              )
            end
          end

          mcp_operation.save!(arguments, user: context.user) do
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
