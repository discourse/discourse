# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class GetTopicViewStats < ForumReadTool
        def self.name
          "discourse_get_topic_view_stats"
        end

        def self.translation_key
          "get_topic_view_stats"
        end

        def self.signature
          signature_with_schema(
            description: "Get ascending daily view totals for a visible topic.",
            parameters: [
              { name: "topic_id", description: "Topic ID", type: "integer", required: true },
              {
                name: "from",
                description: "First date to include, YYYY-MM-DD. Defaults to 30 days ago.",
                type: "string",
              },
              {
                name: "to",
                description: "Last date to include, YYYY-MM-DD. Defaults to today.",
                type: "string",
              },
            ],
          )
        end

        def invoke
          @result_if_truncated = nil
          topic_id = parameters[:topic_id]
          guardian = read_guardian(require_private_conversation: true)
          topic = TopicViewStatsQuery.find_topic(topic_id:, guardian:)
          unless topic && can_read_target_topic?(topic, guardian)
            return { status: "not_found", topic_id: }
          end

          from = parse_date(parameters[:from])
          to = parse_date(parameters[:to])
          stats = TopicViewStatsQuery.call(topic:, guardian:, from:, to:)
          bounded_read_result(
            {
              topic_id: topic.id,
              view_stats:
                stats.map { |stat| { viewed_at: stat.viewed_at.iso8601, views: stat.views } },
              meta: {
                from: parameters[:from],
                to: parameters[:to],
                returned: stats.length,
                upstream_max_rows: TopicViewStatsQuery::MAX_STATS,
              }.compact,
            },
            retry_message: I18n.t("discourse_ai.ai_bot.forum_read.reduce_date_range"),
          )
        rescue Date::Error
          error_response(I18n.t("topic_view_stats.invalid_date"))
        end

        private

        def parse_date(value)
          return if value.nil?
          unless value.is_a?(String) && value.match?(/\A[0-9]{4}-[0-9]{2}-[0-9]{2}\z/)
            raise Date::Error
          end
          Date.iso8601(value)
        end
      end
    end
  end
end
