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

          result =
            Reviewable.with_deleted_content do
              reviewable
                .serializer
                .new(
                  reviewable,
                  root: false,
                  scope: guardian,
                  include_private_conversations: false,
                  claimed_topics: ReviewableClaimedTopic.claimed_hash([reviewable.topic_id]),
                )
                .as_json
            end
          output = {
            reviewable: result,
            available_actions:
              reviewable.actions_for(guardian).bundles.flat_map(&:actions).map(&:server_action),
          }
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
