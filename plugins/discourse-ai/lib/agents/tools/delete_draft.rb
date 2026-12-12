# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class DeleteDraft < RequesterOwnedWriteTool
        def self.name
          "discourse_delete_draft"
        end

        def self.translation_key
          "delete_draft"
        end

        def self.accepted_options
          [option(:include_private_messages, type: :boolean)]
        end

        def self.signature
          signature_with_schema(
            description: "Delete the requesting user's draft at the current sequence.",
            parameters: [
              { name: "draft_key", description: "Exact draft key", type: "string", required: true },
              {
                name: "sequence",
                description: "Current draft sequence",
                type: "integer",
                required: true,
              },
            ],
          )
        end

        def invoke
          draft_key = parameters[:draft_key]
          Draft.delete_for_user(
            guardian: requester_guardian!,
            key: draft_key,
            sequence: parameters[:sequence],
            include_private_messages: options[:include_private_messages] == true,
            requester_only: true,
          )
          { draft_key:, deleted: true }
        rescue Draft::PrivateMessageNotAllowed
          error_response(I18n.t("discourse_ai.ai_bot.forum_write.private_draft_disabled"))
        rescue Draft::TopicNotFound
          error_response(I18n.t("discourse_ai.ai_bot.forum_write.draft_cleanup_from_activity"))
        rescue Draft::OutOfSequence
          error_response(I18n.t("mcp.errors.draft_sequence_conflict"))
        rescue Discourse::InvalidAccess
          private_write_error
        rescue Discourse::InvalidParameters
          error_response(I18n.t("discourse_ai.ai_bot.forum_write.invalid_draft"))
        end
      end
    end
  end
end
