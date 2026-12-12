# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ListReviewableTopics < ModerationReadTool
        def self.name
          "discourse_list_reviewable_topics"
        end

        def self.translation_key
          "list_reviewable_topics"
        end

        def self.signature
          signature_with_schema(
            description:
              "List visible topics with pending review queue items above the current review priority.",
            parameters: [
              { name: "offset", description: "Number of topics to skip", type: "integer" },
              {
                name: "limit",
                description: "Maximum topics to return, up to 100",
                type: "integer",
              },
            ],
          )
        end

        def invoke
          guardian = moderation_guardian!
          values = parameters.compact
          offset = Discourse::Utils.exact_integer(values.fetch(:offset, 0))
          limit = Discourse::Utils.exact_integer(values.fetch(:limit, 100))
          if !offset&.between?(0, Reviewable::MAX_OFFSET) || !limit&.between?(1, 100)
            return error_response(I18n.t("discourse_ai.ai_bot.moderation_read.invalid_page"))
          end

          page =
            Reviewable.pending_topic_page(guardian.user, offset:, limit:) do |scope|
              reviewable_scope(scope, guardian)
            end
          claimed_topics = ReviewableClaimedTopic.claimed_hash(page.topics.map(&:id))
          topics =
            page.topics.map do |topic|
              ReviewableTopicSerializer.new(
                topic,
                root: false,
                scope: guardian,
                stats: page.stats,
                claimed_topics:,
              ).as_json
            end
          has_more = offset + topics.length < page.total
          bounded_read_result(
            {
              topics:,
              total: page.total,
              has_more:,
              next_offset: (offset + topics.length if has_more),
            },
            retry_message: I18n.t("discourse_ai.ai_bot.forum_read.reduce_limit"),
          )
        rescue Discourse::InvalidAccess
          not_allowed
        end
      end
    end
  end
end
