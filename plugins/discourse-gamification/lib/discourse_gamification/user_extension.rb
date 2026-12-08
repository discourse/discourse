# frozen_string_literal: true

module DiscourseGamification
  module UserExtension
    extend ActiveSupport::Concern

    prepended do
      has_many :gamification_leaderboard_scores,
               class_name: "DiscourseGamification::GamificationLeaderboardScore",
               dependent: :destroy
    end

    DEFAULT_SCORE = 0

    def gamification_score
      default_leaderboard_position&.total_score || DEFAULT_SCORE
    end

    def gamification_position
      default_leaderboard_position&.position
    end

    def default_leaderboard
      @default_leaderboard ||=
        DiscourseGamification::GamificationLeaderboard.select(:id, :visible_to_groups_ids).first
    end

    private

    def default_leaderboard_position
      return if !default_leaderboard

      DiscourseGamification::GamificationLeaderboard.find_position_by(
        leaderboard_id: default_leaderboard.id,
        period: "all_time",
        for_user_id: id,
      )
    rescue DiscourseGamification::LeaderboardCachedView::NotReadyError
      Jobs.enqueue(Jobs::GenerateLeaderboardPositions, leaderboard_id: default_leaderboard.id)

      nil
    end
  end
end
