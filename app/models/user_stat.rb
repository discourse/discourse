# frozen_string_literal: true
class UserStat < ActiveRecord::Base
  belongs_to :user, inverse_of: :user_stat
  after_save :trigger_badges

  def self.ensure_consistency!(last_seen = 1.hour.ago)
    reset_bounce_scores
    update_distinct_badge_count
    update_view_counts(last_seen)
    update_first_unread_pm(last_seen)
  end

  UPDATE_UNREAD_MINUTES_AGO = 10
  UPDATE_UNREAD_USERS_LIMIT = 10_000

  UNREAD_CHECKPOINT_LOOKBACK = 1.week
  UNREAD_CHECKPOINT_REFRESH_INTERVAL = 1.week
  HISTORICAL_UNREAD_LIMIT = 1024

  COUNTABLE_POST_CONDITIONS = <<~SQL
    p.deleted_at IS NULL
    AND p.post_type = :regular_post_type
    AND NOT p.hidden
    AND t.deleted_at IS NULL
    AND t.visible
    AND t.archetype = 'regular'
  SQL

  def self.recalculate_likes!(user_ids)
    DB.exec(
      <<~SQL,
        UPDATE user_stats
        SET likes_given = (#{countable_user_actions_count_sql(:like_type)}),
            likes_received = (#{countable_user_actions_count_sql(:was_liked_type)})
        WHERE user_id IN (:user_ids)
      SQL
      user_ids:,
      like_type: UserAction::LIKE,
      was_liked_type: UserAction::WAS_LIKED,
      regular_post_type: Post.types[:regular],
    )
  end

  def self.countable_user_actions_count_sql(action_type)
    <<~SQL
      SELECT COUNT(*)
      FROM user_actions ua
      INNER JOIN posts p ON p.id = ua.target_post_id
      INNER JOIN topics t ON t.id = p.topic_id
      WHERE ua.user_id = user_stats.user_id
        AND ua.action_type = :#{action_type}
        AND #{COUNTABLE_POST_CONDITIONS}
    SQL
  end
  private_class_method :countable_user_actions_count_sql

  def self.update_first_unread_pm(last_seen, limit: UPDATE_UNREAD_USERS_LIMIT)
    DB.exec(
      <<~SQL,
    UPDATE user_stats us
    SET first_unread_pm_at = COALESCE(Z.min_date, :now)
    FROM (
      SELECT
        u1.id user_id,
        X.min_date
      FROM users u1
      LEFT JOIN (
        SELECT
          tau.user_id,
          MIN(t.updated_at) min_date
        FROM topic_allowed_users tau
        INNER JOIN topics t ON t.id = tau.topic_id
        INNER JOIN users u ON u.id = tau.user_id
        LEFT JOIN topic_users tu ON t.id = tu.topic_id AND tu.user_id = tau.user_id
        #{SiteSetting.whispers_allowed_groups_map.any? ? "LEFT JOIN group_users gu ON gu.group_id IN (:whisperers_group_ids) AND gu.user_id = u.id" : ""}
        WHERE t.deleted_at IS NULL
        AND t.archetype = :archetype
        AND tu.last_read_post_number < CASE
                                       WHEN u.admin OR u.moderator #{SiteSetting.whispers_allowed_groups_map.any? ? "OR gu.id IS NOT NULL" : ""}
                                       THEN t.highest_staff_post_number
                                       ELSE t.highest_post_number
                                       END
        AND (COALESCE(tu.notification_level, 1) >= 2)
        AND tau.user_id IN (
          SELECT id
          FROM users
          WHERE last_seen_at IS NOT NULL
          AND last_seen_at > :last_seen
          ORDER BY last_seen_at DESC
          LIMIT :limit
        )
        GROUP BY tau.user_id
      ) AS X ON X.user_id = u1.id
      WHERE u1.id IN (
        SELECT id
        FROM users
        WHERE last_seen_at IS NOT NULL
        AND last_seen_at > :last_seen
        ORDER BY last_seen_at DESC
        LIMIT :limit
      )
    ) AS Z
    WHERE us.user_id = Z.user_id
    SQL
      archetype: Archetype.private_message,
      now: UPDATE_UNREAD_MINUTES_AGO.minutes.ago,
      last_seen: last_seen,
      limit: limit,
      whisperers_group_ids: SiteSetting.whispers_allowed_groups_map,
    )
  end

  def self.invalidate_unread_checkpoint!(user_id)
    where(user_id:).update_all(unread_checkpoint_at: nil, historical_unread_topic_ids: [])
  end

  # A topic edit already advances updated_at. Locking readers' user_stats there
  # can deadlock with another editor. Subscription changes need one invalidation
  # per reader, atomic with the promotions. Both paths return the number changed.
  def self.tracking_update_builder(sql, topic_touched: false)
    return DB.build("WITH changed AS (#{sql}) SELECT COUNT(*) FROM changed") if topic_touched

    DB.build <<~SQL
      WITH changed AS (#{sql}), invalidated AS (
        UPDATE user_stats
        SET unread_checkpoint_at = NULL, historical_unread_topic_ids = '{}'
        WHERE user_id IN (SELECT user_id FROM changed WHERE needs_invalidation)
      )
      SELECT COUNT(*) FROM changed
    SQL
  end

  # Updating the row in the tracking transaction fences out an in-flight refresh.
  # Prioritize newly tracked historical topics until the next refresh. Keep recent
  # IDs only if there is room, in case a concurrent backdate misses this reader.
  def self.repair_unread_checkpoint!(user_id:, topic_id:)
    DB.exec(
      <<~SQL,
        UPDATE user_stats us
        SET historical_unread_topic_ids = CASE
              WHEN t.updated_at < us.unread_checkpoint_at
              THEN (array_prepend(t.id, array_remove(us.historical_unread_topic_ids, t.id)))[1 : :max_ids]
              WHEN us.unread_checkpoint_at IS NOT NULL
                AND cardinality(us.historical_unread_topic_ids) < :max_ids
                AND NOT t.id = ANY(us.historical_unread_topic_ids)
              THEN array_append(us.historical_unread_topic_ids, t.id)
              ELSE us.historical_unread_topic_ids
            END
        FROM topic_users tu JOIN topics t ON t.id = tu.topic_id
        WHERE us.user_id = :user_id AND tu.user_id = us.user_id AND tu.topic_id = :topic_id
          AND t.archetype <> 'private_message'
          AND tu.notification_level >= :tracking
          AND tu.last_read_post_number < GREATEST(t.highest_post_number, t.highest_staff_post_number)
      SQL
      user_id:,
      topic_id:,
      tracking: TopicUser.notification_levels[:tracking],
      max_ids: HISTORICAL_UNREAD_LIMIT,
    )
  end

  # Fetch separately: joining user_stats prevents the planner from using the
  # timestamp and primary key indexes to narrow the topics scan.
  def self.unread_checkpoint_filter_sql(user_id, unified: false)
    stat =
      select(
        :unread_checkpoint_at,
        :unread_checkpoint_refreshed_at,
        :historical_unread_topic_ids,
      ).find_by(user_id:)
    return "TRUE" unless stat

    if stat.unread_checkpoint_due?
      DB.after_commit { Jobs::RefreshUnreadCheckpoint.enqueue(user_id) }
    end

    checkpoint = stat.unread_checkpoint_at
    unless checkpoint
      # Without a bound the OR with New scans every topic, even for a reader
      # tracking none. Use the covering index only for a complete, small set.
      return "TRUE" unless unified
      tracked =
        TopicUser
          .where(user_id:)
          .where("notification_level >= ?", TopicUser.notification_levels[:tracking])
          .limit(HISTORICAL_UNREAD_LIMIT + 1)
          .pluck(:topic_id)
      return "TRUE" if tracked.size > HISTORICAL_UNREAD_LIMIT
      return "FALSE" if tracked.empty?
      return DB.sql_fragment("topics.id IN (?)", tracked)
    end

    ids = stat.historical_unread_topic_ids
    return DB.sql_fragment("topics.updated_at >= ?", checkpoint) if ids.blank?

    DB.sql_fragment("(topics.updated_at >= ? OR topics.id IN (?))", checkpoint, ids)
  end

  def unread_checkpoint_due?
    !unread_checkpoint_at || !unread_checkpoint_refreshed_at ||
      unread_checkpoint_refreshed_at <= UNREAD_CHECKPOINT_REFRESH_INTERVAL.ago
  end

  # Keep candidates independent of visibility, category membership and whisper
  # access. The live query applies those checks, even if access has changed.
  # Only the newest historical candidates supplement the live window. Older
  # topics can resurface on activity without changing the reader's position.
  def self.refresh_unread_checkpoint(user_id)
    refreshed_at = Time.current
    DB.exec(
      <<~SQL,
        UPDATE user_stats us
        SET unread_checkpoint_refreshed_at = :refreshed_at,
            unread_checkpoint_at = :checkpoint,
            historical_unread_topic_ids = ARRAY(
              SELECT t.id
              FROM topic_users tu
              JOIN topics t ON t.id = tu.topic_id
              WHERE tu.user_id = :user_id AND tu.notification_level >= :tracking
                AND tu.last_read_post_number < GREATEST(t.highest_post_number, t.highest_staff_post_number)
                AND t.archetype <> 'private_message' AND t.updated_at < :checkpoint
              ORDER BY t.updated_at DESC, t.id DESC
              LIMIT :max_ids
            )
        -- Compare against the statement snapshot, including when the UPDATE
        -- waits for a concurrent repair that leaves the same cutoff in place.
        WHERE us.user_id = :user_id
          AND us.ctid = (SELECT ctid FROM user_stats WHERE user_id = :user_id)
      SQL
      user_id:,
      refreshed_at:,
      tracking: TopicUser.notification_levels[:tracking],
      checkpoint: refreshed_at - UNREAD_CHECKPOINT_LOOKBACK,
      max_ids: HISTORICAL_UNREAD_LIMIT,
    )
  end

  def self.reset_bounce_scores
    UserStat
      .where("reset_bounce_score_after < now()")
      .where("bounce_score > 0")
      .update_all(bounce_score: 0)
  end

  # Updates the denormalized view counts for all users
  def self.update_view_counts(last_seen = 1.hour.ago)
    # NOTE: we only update the counts for users we have seen in the last hour
    #  this avoids a very expensive query that may run on the entire user base
    #  we also ensure we only touch the table if data changes

    # Update denormalized topics_entered
    DB.exec(<<~SQL, seen_at: last_seen)
      UPDATE user_stats SET topics_entered = X.c
       FROM
      (SELECT v.user_id, COUNT(topic_id) AS c
       FROM topic_views AS v
       WHERE v.user_id IN (
          SELECT u1.id FROM users u1 where u1.last_seen_at > :seen_at
       )
       GROUP BY v.user_id) AS X
      WHERE
        X.user_id = user_stats.user_id AND
        X.c <> topics_entered
    SQL

    # Update denormalized posts_read_count
    DB.exec(<<~SQL, seen_at: last_seen)
      WITH filtered_users AS (
        SELECT id FROM users u
        JOIN user_stats ON user_id = u.id
        WHERE last_seen_at > :seen_at
        AND posts_read_count < 10000
      )
      UPDATE user_stats SET posts_read_count = X.c
      FROM (SELECT pt.user_id, COUNT(*) as c
            FROM filtered_users AS u
            JOIN post_timings AS pt ON pt.user_id = u.id
            JOIN topics t ON t.id = pt.topic_id
            WHERE t.archetype = 'regular'
            AND t.deleted_at IS NULL
            GROUP BY pt.user_id
           ) AS X
      WHERE X.user_id = user_stats.user_id
      AND X.c <> posts_read_count
    SQL
  end

  def self.update_distinct_badge_count(user_ids = [])
    user_ids = user_ids.join(", ")

    sql = <<~SQL
      UPDATE user_stats
      SET distinct_badge_count = x.distinct_badge_count
      FROM (
        SELECT users.id user_id, COUNT(distinct user_badges.badge_id) distinct_badge_count
        FROM users
        LEFT JOIN user_badges ON user_badges.user_id = users.id
                              AND (user_badges.badge_id IN (SELECT id FROM badges WHERE enabled))
        GROUP BY users.id
      ) x
      WHERE user_stats.user_id = x.user_id AND user_stats.distinct_badge_count <> x.distinct_badge_count
      #{"AND user_stats.user_id IN (#{user_ids})" if !user_ids.empty?}
    SQL

    DB.exec sql
  end

  def update_distinct_badge_count
    self.class.update_distinct_badge_count([user_id])
  end

  def self.update_draft_count(user_id = nil)
    if user_id.present?
      draft_count = DB.query_single(<<~SQL, user_id: user_id).first
        UPDATE user_stats
        SET draft_count = (SELECT COUNT(*) FROM drafts WHERE user_id = :user_id)
        WHERE user_id = :user_id
        RETURNING draft_count
      SQL

      MessageBus.publish(
        "/user-drafts/#{user_id}",
        { draft_count: draft_count },
        user_ids: [user_id],
      )
    else
      DB.exec <<~SQL
        UPDATE user_stats
        SET draft_count = new_user_stats.draft_count
        FROM (SELECT user_stats.user_id, COUNT(drafts.id) draft_count
              FROM user_stats
              LEFT JOIN drafts ON user_stats.user_id = drafts.user_id
              GROUP BY user_stats.user_id) new_user_stats
        WHERE user_stats.user_id = new_user_stats.user_id
          AND user_stats.draft_count <> new_user_stats.draft_count
      SQL
    end
  end

  # topic_reply_count is a count of posts in other users' topics
  def calc_topic_reply_count!(start_time = nil)
    sql = <<~SQL
      SELECT COUNT(DISTINCT posts.topic_id) AS count
      FROM posts
      INNER JOIN topics ON topics.id = posts.topic_id
      WHERE posts.user_id = ?
      AND topics.user_id <> posts.user_id
      AND posts.deleted_at IS NULL AND topics.deleted_at IS NULL
      AND topics.archetype <> 'private_message'
      AND posts.post_type <> #{Post.types[:small_action]}
      #{start_time.nil? ? "" : "AND posts.created_at > ?"}
    SQL
    if start_time.nil?
      DB.query_single(sql, user_id).first
    else
      DB.query_single(sql, user_id, start_time).first
    end
  end

  def any_posts
    user.posts.exists?
  end

  MAX_TIME_READ_DIFF = 100
  # attempt to add total read time to user based on previous time this was called
  def self.update_time_read!(id)
    if last_seen = last_seen_cached(id)
      diff = (Time.now.to_f - last_seen.to_f).round
      if diff > 0 && diff < MAX_TIME_READ_DIFF
        update_args = ["time_read = time_read + ?", diff]
        UserStat.where(user_id: id).update_all(update_args)
        UserVisit.where(user_id: id, visited_at: Time.zone.now.to_date).update_all(update_args)
      end
    end
    cache_last_seen(id, Time.now.to_f)
  end

  def update_time_read!
    UserStat.update_time_read!(id)
  end

  def reset_bounce_score!
    update_columns(reset_bounce_score_after: nil, bounce_score: 0)
  end

  def self.last_seen_key(id)
    # frozen
    -"user-last-seen:#{id}"
  end

  def self.last_seen_cached(id)
    Discourse.redis.get(last_seen_key(id))
  end

  def self.cache_last_seen(id, val)
    Discourse.redis.setex(last_seen_key(id), MAX_TIME_READ_DIFF, val)
  end

  def update_pending_posts
    update(pending_posts_count: user.pending_posts.count)
    MessageBus.publish(
      "/u/#{user.username_lower}/counters",
      { pending_posts_count: pending_posts_count },
      user_ids: [user.id],
      group_ids: [Group::AUTO_GROUPS[:staff]],
    )
  end

  protected

  def trigger_badges
    # the user row can already be gone when a save happens mid-deletion
    # (e.g. a stale user_stat created or touched while rendering review
    # queues), and queueing a grant for a missing user raises through
    # after_save and takes the request down
    return if user.nil?
    BadgeGranter.queue_badge_grant(Badge::Trigger::UserChange, user: user)
  end
end

# == Schema Information
#
# Table name: user_stats
#
#  bounce_score                   :float            default(0.0), not null
#  days_visited                   :integer          default(0), not null
#  digest_attempted_at            :datetime
#  distinct_badge_count           :integer          default(0), not null
#  draft_count                    :integer          default(0), not null
#  first_post_created_at          :datetime
#  first_unread_at                :datetime         not null
#  first_unread_pm_at             :datetime         not null
#  flags_agreed                   :integer          default(0), not null
#  flags_disagreed                :integer          default(0), not null
#  flags_ignored                  :integer          default(0), not null
#  historical_unread_topic_ids    :integer          is an Array
#  likes_given                    :integer          default(0), not null
#  likes_received                 :integer          default(0), not null
#  new_since                      :datetime         not null
#  pending_posts_count            :integer          default(0), not null
#  post_count                     :integer          default(0), not null
#  post_edits_count               :integer
#  posts_read_count               :integer          default(0), not null
#  read_faq                       :datetime
#  reset_bounce_score_after       :datetime
#  time_read                      :integer          default(0), not null
#  topic_count                    :integer          default(0), not null
#  topics_entered                 :integer          default(0), not null
#  unread_checkpoint_at           :datetime
#  unread_checkpoint_refreshed_at :datetime
#  user_id                        :integer          not null, primary key
#
