# frozen_string_literal: true

class TopicTimestampChanger
  class InvalidTimestampError < StandardError
  end

  def initialize(timestamp:, topic: nil, topic_id: nil)
    @topic = topic || Topic.with_deleted.find(topic_id)
    @posts = @topic.posts
    @current_timestamp = Time.zone.now
    @timestamp = Time.zone.at(timestamp)

    raise InvalidTimestampError if @timestamp.to_f > @current_timestamp.to_f

    @time_difference = calculate_time_difference
  end

  def change!
    ActiveRecord::Base.transaction do
      last_posted_at = @timestamp

      @posts.each do |post|
        if post.is_first_post?
          update_post(post, @timestamp)
        else
          new_created_at = Time.at(post.created_at.to_f + @time_difference)
          new_created_at = @current_timestamp if new_created_at > @current_timestamp
          last_posted_at = new_created_at if new_created_at > last_posted_at
          update_post(post, new_created_at)
        end
      end

      @topic.reset_bumped_at
      update_topic(last_posted_at)
      timestamp_changed = @topic.saved_change_to_updated_at?

      yield(@topic) if block_given?

      # Publication can lock topic_users during the block. Take user_stats locks
      # last, and only for dates outside the live checkpoint window.
      if timestamp_changed && !@topic.private_message? &&
           @timestamp < UserStat::UNREAD_CHECKPOINT_LOOKBACK.ago
        invalidate_unread_checkpoints
      end
    end

    # Burst the cache for stats
    Discourse.redis.del About.stats_cache_key
  end

  private

  def calculate_time_difference
    @timestamp - @topic.created_at
  end

  def update_topic(last_posted_at)
    @topic.update(created_at: @timestamp, updated_at: @timestamp, last_posted_at: last_posted_at)
  end

  def update_post(post, timestamp)
    post.update(created_at: timestamp, updated_at: timestamp)
  end

  def invalidate_unread_checkpoints
    affected_users =
      TopicUser
        .joins("INNER JOIN topics ON topics.id = topic_users.topic_id")
        .where(topic_id: @topic.id)
        .where("topic_users.notification_level >= ?", TopicUser.notification_levels[:tracking])
        .select("topic_users.user_id")
        .where(<<~SQL)
          topic_users.last_read_post_number < GREATEST(
            topics.highest_post_number,
            topics.highest_staff_post_number
          )
        SQL

    UserStat.invalidate_unread_checkpoint!(affected_users)
  end
end
