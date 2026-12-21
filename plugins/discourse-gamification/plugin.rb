# frozen_string_literal: true

# name: discourse-gamification
# about: Allows admins to create and customize community scoring contests for user accomplishments with leaderboards.
# meta_topic_id: 225916
# version: 0.0.1
# authors: Discourse
# url: https://github.com/discourse/discourse/tree/main/plugins/discourse-gamification
# required_version: 2.7.0

enabled_site_setting :discourse_gamification_enabled

register_asset "stylesheets/common/leaderboard.scss"
register_asset "stylesheets/desktop/leaderboard.scss", :desktop
register_asset "stylesheets/mobile/leaderboard.scss", :mobile
register_asset "stylesheets/common/leaderboard-info-modal.scss"
register_asset "stylesheets/common/leaderboard-minimal.scss"
register_asset "stylesheets/admin/leaderboard.scss", :admin
register_asset "stylesheets/common/gamification-score.scss"

register_svg_icon "crown"
register_svg_icon "award"
register_svg_icon "trophy"

module ::DiscourseGamification
  PLUGIN_NAME = "discourse-gamification"
end

require_relative "lib/discourse_gamification/engine"

after_initialize do
  # route: /admin/plugins/discourse-gamification
  add_admin_route(
    "gamification.admin.title",
    "discourse-gamification",
    { use_new_show_route: true },
  )

  add_api_key_scope(
    :gamification,
    {
      read_score_events: {
        actions: %w[discourse_gamification/admin_gamification_score_event#show],
      },
      create_score_events: {
        actions: %w[discourse_gamification/admin_gamification_score_event#create],
      },
      update_score_events: {
        actions: %w[discourse_gamification/admin_gamification_score_event#update],
      },
    },
  )

  reloadable_patch do
    %w[
      jobs/scheduled/update_scores_for_ten_days
      jobs/scheduled/update_scores_for_today
      jobs/regular/recalculate_scores
      jobs/regular/recalculate_leaderboard_scores
      jobs/regular/generate_leaderboard_positions
      jobs/regular/refresh_leaderboard_positions
      jobs/regular/delete_leaderboard_positions
      jobs/regular/update_stale_leaderboard_positions
      jobs/regular/regenerate_leaderboard_positions
    ].each do |file|
      load "#{__dir__}/#{file}.rb" # rubocop:disable Discourse/Plugins/UseRequireRelative
    end
  end
  require_relative "lib/discourse_gamification/directory_integration"
  require_relative "lib/discourse_gamification/guardian_extension"
  require_relative "lib/discourse_gamification/scorables/scorable"
  require_relative "lib/discourse_gamification/scorables/day_visited"
  require_relative "lib/discourse_gamification/scorables/flag_created"
  require_relative "lib/discourse_gamification/scorables/like_given"
  require_relative "lib/discourse_gamification/scorables/like_received"
  require_relative "lib/discourse_gamification/scorables/post_created"
  require_relative "lib/discourse_gamification/scorables/post_read"
  require_relative "lib/discourse_gamification/scorables/solutions"
  require_relative "lib/discourse_gamification/scorables/time_read"
  require_relative "lib/discourse_gamification/scorables/topic_created"
  require_relative "lib/discourse_gamification/scorables/user_invited"
  require_relative "lib/discourse_gamification/user_extension"
  require_relative "lib/discourse_gamification/scorables/reaction_given"
  require_relative "lib/discourse_gamification/scorables/reaction_received"
  require_relative "lib/discourse_gamification/scorables/chat_reaction_given"
  require_relative "lib/discourse_gamification/scorables/chat_reaction_received"
  require_relative "lib/discourse_gamification/scorables/chat_message_created"
  require_relative "lib/discourse_gamification/recalculate_scores_rate_limiter"
  require_relative "lib/discourse_gamification/leaderboard_cached_view"

  reloadable_patch do |plugin|
    User.prepend(DiscourseGamification::UserExtension)
    Guardian.include(DiscourseGamification::GuardianExtension)
  end

  if respond_to?(:register_discourse_workflows_node)
    register_discourse_workflows_node { DiscourseWorkflows::Nodes::GamificationScore::V1 }
  end

  add_directory_column(
    "gamification_score",
    query: DiscourseGamification::DirectoryIntegration.query,
  )

  add_to_serializer(
    :admin_plugin,
    :extras,
    include_condition: -> { name == "discourse-gamification" && scope&.is_admin? },
  ) do
    {
      gamification_recalculate_scores_remaining:
        DiscourseGamification::RecalculateScoresRateLimiter.remaining,
      gamification_groups:
        Group
          .includes(:flair_upload)
          .all
          .map { |group| BasicGroupSerializer.new(group, root: false, scope: scope).as_json },
      gamification_leaderboards:
        DiscourseGamification::GamificationLeaderboard
          .includes(:created_by)
          .order(updated_at: :desc)
          .map { |leaderboard| AdminLeaderboardSerializer.new(leaderboard, root: false).as_json },
    }
  end

  add_to_class(:user_card_serializer, :default_leaderboard_position) do
    return @default_leaderboard_position if defined?(@default_leaderboard_position)
    @default_leaderboard_position = object.default_leaderboard_position
  end

  add_to_serializer(
    :user_card,
    :gamification_score,
    include_condition: -> do
      object.default_leaderboard.present? && scope.can_see_leaderboard?(object.default_leaderboard)
    end,
  ) do
    default_leaderboard_position&.total_score || DiscourseGamification::UserExtension::DEFAULT_SCORE
  end
  add_to_serializer(
    :user,
    :gamification_position,
    include_condition: -> do
      object.default_leaderboard.present? && scope.can_see_leaderboard?(object.default_leaderboard)
    end,
  ) { default_leaderboard_position&.position }
  add_to_serializer(:site, :default_gamification_leaderboard_id) do
    DiscourseGamification::GamificationLeaderboard.first&.id
  end

  SeedFu.fixture_paths << Rails.root.join("plugins/discourse-gamification/db/fixtures").to_s

  on(:site_setting_changed) do |name|
    next if name != :score_ranking_strategy

    Jobs.enqueue(::Jobs::RegenerateLeaderboardPositions)
  end

  on(:merging_users) do |source_user, target_user|
    DiscourseGamification::GamificationLeaderboardScore.merge_scores(source_user, target_user)
  end
end
