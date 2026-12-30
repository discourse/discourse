# frozen_string_literal: true

describe Jobs::RecalculateScores do
  fab!(:current_user, :admin)
  fab!(:leaderboard, :gamification_leaderboard)

  before { RateLimiter.enable }

  it "publishes MessageBus and executes job" do
    since = 10.days.ago
    DiscourseGamification::GamificationLeaderboardScore.expects(:calculate_all).with(
      since_date: since,
    )

    DiscourseGamification::LeaderboardCachedView.expects(:regenerate_all)

    messages =
      MessageBus.track_publish("/recalculate_scores") do
        Jobs::RecalculateScores.new.execute({ since: since, user_id: current_user.id })
      end

    expect(messages.map(&:data)).to eq([{ success: true, remaining: 5 }])
    expect(messages.first.audience).to eq(MessageBus.audience(:user, current_user.id))
  end
end
