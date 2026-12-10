# frozen_string_literal: true

module MemberOnboarding
  module Reporting
    METRICS = %w[
      seen
      clicked
      engaged
      clicked_all
      completed
      dismissed
      dismissed_without_completion
    ].freeze

    def self.summary(start_date: nil, end_date: nil)
      DB.query_hash(<<~SQL, start_date:, end_date:).first
        WITH states AS (
          SELECT user_id, dismissed_at, completed_at, clicked_all_at
          FROM member_onboarding_user_states
          WHERE seen_at IS NOT NULL
            AND (:start_date IS NULL OR seen_at >= :start_date)
            AND (:end_date IS NULL OR seen_at <= :end_date)
        )
        SELECT
          COUNT(*) AS seen,
          COUNT(*) FILTER (
            WHERE EXISTS (
              SELECT 1 FROM member_onboarding_user_items ui
              WHERE ui.user_id = states.user_id AND ui.first_clicked_at IS NOT NULL
            )
          ) AS clicked,
          COUNT(clicked_all_at) AS clicked_all,
          COUNT(*) FILTER (
            WHERE EXISTS (
              SELECT 1 FROM member_onboarding_user_items ui
              WHERE ui.user_id = states.user_id AND ui.first_completed_at IS NOT NULL
            )
          ) AS engaged,
          COUNT(completed_at) AS completed,
          COUNT(dismissed_at) AS dismissed,
          COUNT(*) FILTER (
            WHERE dismissed_at IS NOT NULL AND NOT EXISTS (
              SELECT 1 FROM member_onboarding_user_items ui
              WHERE ui.user_id = states.user_id AND ui.first_completed_at <= states.dismissed_at
            )
          ) AS dismissed_without_completion
        FROM states
      SQL
    end

    def self.item_counts(start_date: nil, end_date: nil)
      DB.query(<<~SQL, start_date:, end_date:).index_by(&:item_id)
        SELECT
          ui.item_id,
          COUNT(ui.first_clicked_at) AS clicked,
          COUNT(ui.first_completed_at) AS completed
        FROM member_onboarding_user_items ui
        JOIN member_onboarding_user_states s ON s.user_id = ui.user_id
        WHERE s.seen_at IS NOT NULL
          AND (:start_date IS NULL OR s.seen_at >= :start_date)
          AND (:end_date IS NULL OR s.seen_at <= :end_date)
        GROUP BY ui.item_id
      SQL
    end

    def self.statistics
      counts = summary
      stats = counts.merge("enabled" => SiteSetting.enable_member_onboarding ? 1 : 0)
      %w[engaged completed dismissed].each do |metric|
        stats["#{metric}_percent"] = (
          counts["seen"].zero? ? 0.0 : (100.0 * counts[metric] / counts["seen"]).round(2)
        )
      end

      items = Checklist.load.items
      Item::SEEDS.each_key do |seed_key|
        stats["default_#{seed_key}"] = items.any? { |item| item.seed_key == seed_key } ? 1 : 0
      end
      custom = items.reject(&:seeded?)
      stats["custom_items"] = custom.size
      LinkTypes.all.each do |type|
        stats["custom_#{type}"] = custom.count { |item| item.link_type == type }
      end
      stats
    end
  end
end
