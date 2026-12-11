# frozen_string_literal: true

class TopicViewStatsQuery
  MAX_STATS = 300
  DEFAULT_RANGE_DAYS = 30

  def self.find_topic(topic_id:, guardian:)
    topic_id = Discourse::Utils.exact_integer(topic_id)
    return unless topic_id&.positive?

    topic = Topic.find_by(id: topic_id)
    topic if topic && guardian.can_see?(topic)
  end

  def self.call(topic:, guardian:, from: nil, to: nil)
    guardian.ensure_can_see!(topic)
    from ||= DEFAULT_RANGE_DAYS.days.ago.to_date
    to ||= Date.current

    TopicViewStat
      .where(topic_id: topic.id, viewed_at: from..to)
      .order(viewed_at: :desc)
      .limit(MAX_STATS)
      .reverse
  end
end
