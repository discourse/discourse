# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class GetReviewQueueCount < ModerationReadTool
        def self.name
          "discourse_get_review_queue_count"
        end

        def self.translation_key
          "get_review_queue_count"
        end

        def self.signature
          signature_with_schema(
            description: "Count visible pending review queue items.",
            parameters: [],
          )
        end

        def invoke
          guardian = moderation_guardian!
          {
            count:
              reviewable_scope(Reviewable.list_for(guardian.user, preload: false), guardian).count,
            status: "pending",
          }
        rescue Discourse::InvalidAccess
          not_allowed
        end
      end
    end
  end
end
