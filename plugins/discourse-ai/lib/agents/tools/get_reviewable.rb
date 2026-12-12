# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class GetReviewable < ModerationReadTool
        def self.name
          "discourse_get_reviewable"
        end

        def self.translation_key
          "get_reviewable"
        end

        def self.signature
          signature_with_schema(
            description: "Get one visible review queue item and its available actions.",
            parameters: [
              {
                name: "reviewable_id",
                description: "Reviewable ID",
                type: "integer",
                required: true,
              },
              {
                name: "include_explanation",
                description: "Include the review score explanation",
                type: "boolean",
              },
            ],
          )
        end

        def invoke
          guardian = moderation_guardian!
          reviewable =
            Reviewable.with_deleted_content do
              reviewable_scope(Reviewable.viewable_by(guardian.user), guardian).find_by(
                id: Discourse::Utils.exact_integer(parameters[:reviewable_id]),
              )
            end
          return error_response(I18n.t("mcp.errors.reviewable_not_found")) unless reviewable

          serializer =
            reviewable.is_a?(ReviewableUser) ? BasicReviewableUserSerializer : reviewable.serializer
          result =
            Reviewable.with_deleted_content do
              serializer.new(
                reviewable,
                root: false,
                scope: guardian,
                include_private_conversations: false,
                include_raw_email: false,
                suppress_actions: reviewable.requires_human_approval?,
                claimed_topics: ReviewableClaimedTopic.claimed_hash([reviewable.topic_id]),
              ).as_json
            end
          actions = []
          if !reviewable.requires_human_approval?
            actions =
              reviewable.actions_for(guardian).bundles.flat_map(&:actions).map(&:server_action)
          end
          output = { reviewable: result, available_actions: actions }
          output[:explanation] = reviewable.explain_score if parameters[:include_explanation] ==
            true
          bounded_read_result(
            output,
            retry_message: I18n.t("discourse_ai.ai_bot.moderation_read.result_too_large"),
          )
        rescue Discourse::InvalidAccess
          not_allowed
        end
      end
    end
  end
end
