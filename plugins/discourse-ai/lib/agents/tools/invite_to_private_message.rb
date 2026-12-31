# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class InviteToPrivateMessage < PrivateMessageWriteTool
        MCP_IDENTIFIER = "discourse_invite_to_private_message"

        def self.signature
          {
            name: name,
            description:
              "Invites a user, group, or email address to a personal message the requester takes part in. Cannot invite participants to the current AI conversation.",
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

          mcp_operation.invite!(arguments, guardian: context.user.guardian, members_only: true)
        end
      end
    end
  end
end
