# frozen_string_literal: true

class PostTiming < ActiveRecord::Base
  belongs_to :topic
  belongs_to :user

  validates :post_number, presence: true
  validates :msecs, presence: true

  def self.pretend_read(topic_id, actual_read_post_number, pretend_read_post_number, user_ids = nil)
    # This is done in SQL cause the logic is quite tricky and we want to do this in one db hit
    #
    user_ids_condition = user_ids.present? ? "AND user_id = ANY(ARRAY[:user_ids]::int[])" : ""
    sql_query = <<-SQL
      INSERT INTO post_timings(topic_id, user_id, post_number, msecs)
              SELECT :topic_id, user_id, :pretend_read_post_number, 1
              FROM post_timings pt
              WHERE topic_id = :topic_id AND
                    post_number = :actual_read_post_number
                    #{user_ids_condition}
                    AND NOT EXISTS (
                        SELECT 1 FROM post_timings pt1
                        WHERE pt1.topic_id = pt.topic_id AND
                              pt1.post_number = :pretend_read_post_number AND
                              pt1.user_id = pt.user_id
                    )
    SQL

    params = {
      pretend_read_post_number: pretend_read_post_number,
      topic_id: topic_id,
      actual_read_post_number: actual_read_post_number,
    }
    params[:user_ids] = user_ids if user_ids.present?

    DB.exec(sql_query, params)

    TopicUser.update_last_read_post_number(topic_id:)
  end

  def self.record_new_timing(args)
    record_new_timings(
      topic_id: args[:topic_id],
      user_id: args[:user_id],
      timings: [[args[:post_number], args[:msecs]]],
    )
  end

  def self.record_new_timings(topic_id:, user_id:, timings:, private_message: nil)
    return [] if timings.empty?

    sorted_timings = timings.sort_by { |post_number, _| post_number.to_i }

    inserted =
      PostTiming.transaction do
        rows =
          DB.query_single(
            <<~SQL,
              INSERT INTO post_timings (topic_id, user_id, post_number, msecs)
              SELECT :topic_id, :user_id, x.post_number, x.msecs
              FROM unnest(ARRAY[:post_numbers]::int[], ARRAY[:msecs]::int[]) AS x(post_number, msecs)
              ON CONFLICT (topic_id, post_number, user_id) DO NOTHING
              RETURNING post_number
            SQL
            topic_id: topic_id,
            user_id: user_id,
            post_numbers: sorted_timings.map { |post_number, _| post_number.to_i },
            msecs: sorted_timings.map { |_, msecs| msecs.to_i },
          )

        if rows.present?
          is_pm =
            if private_message.nil?
              Topic.with_deleted.exists?(id: topic_id, archetype: Archetype.private_message)
            else
              private_message
            end

          if !is_pm
            UserStat.where(user_id: user_id).update_all(
              ["posts_read_count = posts_read_count + ?", rows.length],
            )
          end
        end

        rows
      end

    # concurrency is hard, we are not running serialized so this can possibly
    # still happen, if it happens we just don't care, its an invalid record anyway
    return [] if inserted.empty?

    inserted.each do |post_number|
      Post.where(topic_id: topic_id, post_number: post_number).update_all("reads = reads + 1")
    end

    inserted
  end

  # Increases a timer if a row exists, otherwise create it
  def self.record_timing(args)
    rows = DB.exec(<<~SQL, args)
      UPDATE post_timings
       SET msecs = msecs + :msecs
       WHERE topic_id = :topic_id
        AND user_id = :user_id
        AND post_number = :post_number
    SQL

    record_new_timing(args) if rows == 0
  end

  def self.destroy_last_for(user, topic_id: nil, topic: nil)
    topic ||= Topic.find(topic_id)
    post_number = user.whisperer? ? topic.highest_staff_post_number : topic.highest_post_number

    last_read = post_number - 1

    PostTiming.transaction do
      destroyed_count =
        PostTiming.where(
          "topic_id = ? AND user_id = ? AND post_number > ?",
          topic.id,
          user.id,
          last_read,
        ).delete_all
      last_read = nil if last_read < 1

      # the TopicUser reset below must still run without timing rows;
      # only the read count must not go negative
      TopicUser.where(user_id: user.id, topic_id: topic.id).update_all(
        last_read_post_number: last_read,
      )

      topic.posts.find_by(post_number: post_number)&.decrement!(:reads) if destroyed_count > 0

      if topic.private_message?
        set_minimum_first_unread_pm!(topic: topic, user_id: user.id, date: topic.updated_at)
      else
        set_minimum_first_unread!(user_id: user.id, date: topic.updated_at)
      end
    end
  end

  def self.destroy_for(user_id, topic_ids)
    PostTiming.transaction do
      destroyed_timings = DB.query(<<~SQL, user_id: user_id, topic_ids: topic_ids)
        DELETE FROM post_timings
        WHERE user_id = :user_id AND topic_id IN (:topic_ids)
        RETURNING topic_id, post_number
      SQL

      TopicUser.where("user_id = ? and topic_id in (?)", user_id, topic_ids).delete_all

      destroyed_timings
        .group_by(&:topic_id)
        .each do |topic_id, timings|
          Post.where(topic_id: topic_id, post_number: timings.map(&:post_number)).update_all(
            "reads = reads - 1",
          )
        end

      topics = Topic.where(id: topic_ids)

      if (date = topics.listable_topics.minimum(:updated_at))
        set_minimum_first_unread!(user_id:, date:)
      end

      topics.private_messages.find_each do |topic|
        set_minimum_first_unread_pm!(topic:, user_id:, date: topic.updated_at)
      end
    end
  end

  def self.set_minimum_first_unread_pm!(topic:, user_id:, date:)
    if topic.topic_allowed_users.exists?(user_id: user_id)
      UserStat.where("first_unread_pm_at > ? AND user_id = ?", date, user_id).update_all(
        first_unread_pm_at: date,
      )
    else
      DB.exec(<<~SQL, date: date, user_id: user_id, topic_id: topic.id)
      UPDATE group_users gu
      SET first_unread_pm_at = :date
      FROM (
        SELECT
          gu2.user_id,
          gu2.group_id
        FROM group_users gu2
        INNER JOIN topic_allowed_groups tag ON tag.group_id = gu2.group_id AND tag.topic_id = :topic_id
        WHERE gu2.user_id = :user_id
      ) Y
      WHERE gu.user_id = Y.user_id AND gu.group_id = Y.group_id
      SQL
    end
  end

  def self.set_minimum_first_unread!(user_id:, date:)
    DB.exec(<<~SQL, date: date, user_id: user_id)
      UPDATE user_stats
      SET first_unread_at = :date
      WHERE first_unread_at > :date AND
            user_id = :user_id
    SQL
  end

  MAX_READ_TIME_PER_BATCH = 60 * 1000.0

  def self.process_timings(current_user, topic_id, topic_time, timings, opts = {})
    lookup_column = current_user.whisperer? ? "highest_staff_post_number" : "highest_post_number"
    topic_info = DB.query_array(<<~SQL, topic_id: topic_id).first
      SELECT #{lookup_column}, archetype, deleted_at
      FROM topics
      WHERE id = :topic_id
    SQL

    highest_post_number, archetype, deleted_at = topic_info

    # does not exist log nothing
    return if highest_post_number.nil?

    UserStat.update_time_read!(current_user.id)

    max_time_per_post =
      ((Time.now - current_user.created_at) * 1000.0).to_i.clamp(0, MAX_READ_TIME_PER_BATCH.to_i)

    normalized = {}
    timings.each do |post_number, time|
      post_number = post_number.to_i
      next if post_number < 1 || post_number > highest_post_number
      normalized[post_number] ||= time.to_i.clamp(0, max_time_per_post)
    end

    post_numbers = normalized.keys.sort
    highest_seen = post_numbers.last || 1
    new_posts_read = 0

    if post_numbers.present?
      existing_post_numbers =
        DB.query_single(
          <<~SQL,
            UPDATE post_timings t
            SET msecs = LEAST(t.msecs::bigint + x.msecs, 2147483647)
            FROM unnest(ARRAY[:post_numbers]::int[], ARRAY[:msecs]::int[]) AS x(post_number, msecs)
            WHERE t.topic_id = :topic_id
              AND t.user_id = :user_id
              AND t.post_number = x.post_number
            RETURNING t.post_number
          SQL
          topic_id: topic_id,
          user_id: current_user.id,
          post_numbers: post_numbers,
          msecs: post_numbers.map { |post_number| normalized[post_number] },
        )

      missing_post_numbers = post_numbers - existing_post_numbers
      if missing_post_numbers.present?
        inserted =
          PostTiming.record_new_timings(
            topic_id: topic_id,
            user_id: current_user.id,
            timings:
              missing_post_numbers.map { |post_number| [post_number, normalized[post_number]] },
            private_message: archetype == Archetype.private_message,
          )
        is_regular = deleted_at.nil? && archetype == Archetype.default
        new_posts_read = inserted.length if is_regular
      end
    end

    total_changed = 0
    if post_numbers.present?
      total_changed = Notification.mark_posts_read(current_user, topic_id, post_numbers)
    end

    topic_time = topic_time.to_i.clamp(0, max_time_per_post)

    TopicUser.update_last_read(
      current_user,
      topic_id,
      highest_seen,
      new_posts_read,
      topic_time,
      opts,
    )
    TopicGroup.update_last_read(current_user, topic_id, highest_seen)

    current_user.publish_notifications_state if total_changed > 0
  end
end

# == Schema Information
#
# Table name: post_timings
#
#  msecs       :integer          not null
#  post_number :integer          not null
#  topic_id    :integer          not null
#  user_id     :integer          not null
#
# Indexes
#
#  index_post_timings_on_user_id  (user_id)
#  post_timings_unique            (topic_id,post_number,user_id) UNIQUE
#
