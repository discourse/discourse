# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ReplyPrivateMessage < PrivateMessageWriteTool
        MCP_IDENTIFIER = "discourse_reply_private_message"

        def self.signature
          {
            name: name,
            description:
              "Replies to a personal message the requester takes part in, as the requester.",
            json_schema: mcp_json_schema(without: [:author_username]),
          }
        end

        protected

        def description_args
          { topic_id: parameters[:topic_id] }
        end

        private

        def perform(arguments)
          if targets_active_conversation?(arguments)
            return error_response(I18n.t("discourse_ai.ai_bot.personal_writes.errors.not_allowed"))
          end

          mcp_operation.reply!(
            arguments,
            guardian: context.user.guardian,
            members_only: true,
            custom_fields: bypass_ai_reply_custom_fields,
          )
        end
      end
    end
  end
end
