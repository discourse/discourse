# frozen_string_literal: true

# This class is used to mirror unread and new status back to end users
# in JavaScript there is a mirror class that is kept in-sync using MessageBus
# the allows end users to always know which topics have unread posts in them
# and which topics are new. This is used in various places in the UI, such as
# counters, indicators, and messages at the top of topic lists, so the user
# knows there is something worth reading at a glance.
#
# The TopicTrackingState.report data is preloaded in ApplicationController
# for the current user under the topicTrackingStates key, and the existing
# state is loaded into memory on page load. From there the MessageBus is
# used to keep topic state up to date, as well as syncing with topics from
# corresponding lists fetched from the server (e.g. the /new, /latest,
# /unread topic lists).
#
# See discourse/app/models/topic-tracking-state.js
class TopicTrackingState
  include ActiveModel::SerializerSupport
  include TopicTrackingStatePublishable

  UNREAD_MESSAGE_TYPE = "unread"
  LATEST_MESSAGE_TYPE = "latest"
  MUTED_MESSAGE_TYPE = "muted"
  UNMUTED_MESSAGE_TYPE = "unmuted"
  NEW_TOPIC_MESSAGE_TYPE = "new_topic"
  RECOVER_MESSAGE_TYPE = "recover"
  DELETE_MESSAGE_TYPE = "delete"
  DESTROY_MESSAGE_TYPE = "destroy"
  READ_MESSAGE_TYPE = "read"
  DISMISS_NEW_MESSAGE_TYPE = "dismiss_new"
  DISMISS_NEW_POSTS_MESSAGE_TYPE = "dismiss_new_posts"
  MAX_TOPICS = 5000

  NEW_MESSAGE_BUS_CHANNEL = "/new"
  LATEST_MESSAGE_BUS_CHANNEL = "/latest"
  UNREAD_MESSAGE_BUS_CHANNEL = "/unread"
  RECOVER_MESSAGE_BUS_CHANNEL = "/recover"
  DELETE_MESSAGE_BUS_CHANNEL = "/delete"
  DESTROY_MESSAGE_BUS_CHANNEL = "/destroy"

  def self.publish_new(topic)
    return unless topic.regular?

    payload = {
      last_read_post_number: nil,
      highest_post_number: 1,
      created_at: topic.created_at,
      category_id: topic.category_id,
      archetype: topic.archetype,
      created_in_new_period: true,
    }

    payload[:tags] = topic.tags.pluck(:id).map { |id| { id: id } } if include_tags_in_report?

    message = { topic_id: topic.id, message_type: NEW_TOPIC_MESSAGE_TYPE, payload: payload }

    publish_to_topic_audience(NEW_MESSAGE_BUS_CHANNEL, message, topic)
    publish_read(topic.id, 1, topic.user)
  end

  def self.publish_latest(topic)
    return unless topic.regular?

    payload = {
      bumped_at: topic.bumped_at,
      category_id: topic.category_id,
      archetype: topic.archetype,
    }

    payload[:tags] = topic.tags.pluck(:id).map { |id| { id: id } } if include_tags_in_report?

    message = { topic_id: topic.id, message_type: LATEST_MESSAGE_TYPE, payload: }

    publish_to_topic_audience(LATEST_MESSAGE_BUS_CHANNEL, message, topic)
  end

  def self.unread_channel_key(user_id)
    "/unread/#{user_id}"
  end

  def self.publish_muted(topic, whisper:)
    return unless topic.regular?

    scope =
      topic
        .topic_users
        .where(notification_level: NotificationLevels.all[:muted])
        .joins(:user)
        .where("users.last_seen_at > ?", 7.days.ago)
        .order("users.last_seen_at DESC")
        .limit(100)
    user_ids = restrict_to_audience(scope, :user_id, topic, whisper:).pluck(:user_id)
    return if user_ids.blank?

    message = { topic_id: topic.id, message_type: MUTED_MESSAGE_TYPE }

    MessageBus.publish(LATEST_MESSAGE_BUS_CHANNEL, message.as_json, user_ids: user_ids)
  end

  def self.publish_unmuted(topic, whisper:)
    return unless topic.regular?

    scope =
      User
        .watching_topic(topic)
        .where("users.last_seen_at > ?", 7.days.ago)
        .order("users.last_seen_at DESC")
        .limit(100)
    user_ids = restrict_to_audience(scope, :id, topic, whisper:).pluck(:id)
    return if user_ids.blank?

    message = { topic_id: topic.id, message_type: UNMUTED_MESSAGE_TYPE }

    MessageBus.publish(LATEST_MESSAGE_BUS_CHANNEL, message.as_json, user_ids: user_ids)
  end

  def self.publish_unread(post)
    return unless post.topic.regular?
    return if post.small_action?
    # TODO at high scale we are going to have to defer this,
    #   perhaps cut down to users that are around in the last 7 days as well

    # We don't need to publish unread to the person who just made the post,
    # this is why they are excluded from the initial scope.
    scope =
      TopicUser.tracking(post.topic_id).includes(user: :user_stat).where.not(user_id: post.user_id)
    scope =
      DiscoursePluginRegistry.apply_modifier(
        :topic_tracking_state_publish_unread_scope,
        scope,
        post,
      )

    user_ids =
      restrict_to_audience(scope, :user_id, post.topic, whisper: post.whisper?).pluck(:user_id)
    return if user_ids.empty?

    payload = {
      highest_post_number: post.post_number,
      updated_at: post.topic.updated_at,
      created_at: post.created_at,
      category_id: post.topic.category_id,
      archetype: post.topic.archetype,
    }

    payload[:tags] = post.topic.tags.pluck(:id).map { |id| { id: id } } if include_tags_in_report?

    message = { topic_id: post.topic_id, message_type: UNREAD_MESSAGE_TYPE, payload: payload }

    MessageBus.publish(UNREAD_MESSAGE_BUS_CHANNEL, message.as_json, user_ids: user_ids)
  end

  def self.publish_recover(topic)
    return unless topic.regular?

    message = { topic_id: topic.id, message_type: RECOVER_MESSAGE_TYPE }

    publish_to_topic_audience(RECOVER_MESSAGE_BUS_CHANNEL, message, topic)
  end

  # Called when a topic's category changes.
  # If moving to a more restricted category, users who lost access need to
  # have the topic removed from their tracking state.
  def self.publish_category_change(topic, old_category)
    return if !SiteSetting.experimental_topic_category_change_notification
    return unless topic.regular?

    old_restricted = old_category&.read_restricted?
    new_restricted = topic.category&.read_restricted?

    if !old_restricted && new_restricted
      # Moving from public to restricted category
      # First, notify ALL users to remove topic (those who lost access)
      message = { topic_id: topic.id, message_type: DELETE_MESSAGE_TYPE }
      MessageBus.publish(DELETE_MESSAGE_BUS_CHANNEL, message.as_json, group_ids: nil)

      # Then, notify users who CAN see the new category with updated info
      publish_latest(topic)
    elsif old_restricted && !new_restricted
      # Moving from restricted to public category
      # Notify all users of the now-visible topic
      publish_latest(topic)
    elsif old_category&.id != topic.category_id
      # Category changed but restriction level didn't change
      # Just publish the updated category info
      publish_latest(topic)
    end
  end

  def self.publish_delete(topic)
    return unless topic.regular?

    group_ids = secure_category_group_ids(topic)

    message = { topic_id: topic.id, message_type: DELETE_MESSAGE_TYPE }

    MessageBus.publish("/delete", message.as_json, group_ids: group_ids)
  end

  def self.publish_destroy(topic)
    return unless topic.regular?

    group_ids = secure_category_group_ids(topic)

    message = { topic_id: topic.id, message_type: DESTROY_MESSAGE_TYPE }

    MessageBus.publish(DESTROY_MESSAGE_BUS_CHANNEL, message.as_json, group_ids: group_ids)
  end

  def self.publish_read(topic_id, last_read_post_number, user, notification_level = nil)
    publish_read_message(
      message_type: READ_MESSAGE_TYPE,
      channel_name: unread_channel_key(user.id),
      topic_id: topic_id,
      user: user,
      last_read_post_number: last_read_post_number,
      notification_level: notification_level,
    )
  end

  def self.publish_dismiss_new(user_id, topic_ids: [])
    message = { message_type: DISMISS_NEW_MESSAGE_TYPE, payload: { topic_ids: topic_ids } }
    MessageBus.publish(unread_channel_key(user_id), message.as_json, user_ids: [user_id])
  end

  def self.publish_dismiss_new_posts(user_id, topic_ids: [])
    message = { message_type: DISMISS_NEW_POSTS_MESSAGE_TYPE, payload: { topic_ids: topic_ids } }
    MessageBus.publish(unread_channel_key(user_id), message.as_json, user_ids: [user_id])
  end

  def self.new_filter_sql
    where_clause_sql(
      TopicQuery.new_filter(Topic, treat_as_new_topic_clause_sql: treat_as_new_topic_clause),
    ) + " AND topics.created_at > :min_new_topic_date" + " AND dismissed_topic_users.id IS NULL"
  end

  def self.unread_filter_sql(whisperer: false)
    where_clause_sql(TopicQuery.unread_filter(Topic, whisperer: whisperer))
  end

  def self.treat_as_new_topic_clause
    where_clause_sql(
      User.where(
        "GREATEST(CASE
                  WHEN COALESCE(uo.new_topic_duration_minutes, :default_duration) = :always THEN u.created_at
                  WHEN COALESCE(uo.new_topic_duration_minutes, :default_duration) = :last_visit THEN COALESCE(u.previous_visit_at,u.created_at)
                  ELSE (:now::timestamp - INTERVAL '1 MINUTE' * COALESCE(uo.new_topic_duration_minutes, :default_duration))
               END, u.created_at, :min_date)",
        treat_as_new_topic_params,
      ),
    )
  end

  def self.treat_as_new_topic_params
    {
      now: DateTime.now,
      last_visit: User::NewTopicDuration::LAST_VISIT,
      always: User::NewTopicDuration::ALWAYS,
      default_duration: SiteSetting.default_other_new_topic_duration_minutes,
      min_date: Time.at(SiteSetting.min_new_topics_time).to_datetime,
    }
  end

  def self.include_tags_in_report?
    SiteSetting.tagging_enabled
  end

  # Sam: this is a hairy report, in particular I need custom joins and fancy conditions
  #  Dropping to sql_builder so I can make sense of it.
  #
  # Keep in mind, we need to be able to filter on a GROUP of users, and zero in on topic
  #  all our existing scope work does not do this
  #
  # This code needs to be VERY efficient as it is triggered via the message bus and may steal
  #  cycles from usual requests
  def self.report(user, topic_id = nil)
    tag_ids = muted_tag_ids(user)
    sql = new_and_unread_sql(topic_id, user, tag_ids)
    sql = tags_included_wrapped_sql(sql)

    report =
      DB.query(
        sql + "\n\n LIMIT :max_topics",
        {
          user_id: user.id,
          topic_id: topic_id,
          min_new_topic_date: Time.at(SiteSetting.min_new_topics_time).to_datetime,
          max_topics: TopicTrackingState::MAX_TOPICS,
          user_first_unread_at: user.user_stat.first_unread_at,
          logged_in_users: Group::AUTO_GROUPS[:logged_in_users],
        }.merge(treat_as_new_topic_params),
      )

    report
  end

  def self.new_and_unread_sql(topic_id, user, tag_ids)
    hidden_tag_ids =
      if tag_ids.present? && SiteSetting.remove_muted_tags_from_latest == "only_muted"
        DiscourseTagging.invisible_tag_ids(user&.guardian)
      end

    sql =
      report_raw_sql(
        topic_id: topic_id,
        skip_unread: true,
        skip_order: true,
        staff: user.staff?,
        admin: user.admin?,
        whisperer: user.whisperer?,
        user: user,
        muted_tag_ids: tag_ids,
        hidden_tag_ids: hidden_tag_ids,
      )

    sql << "\nUNION ALL\n\n"

    sql << report_raw_sql(
      topic_id: topic_id,
      skip_new: true,
      skip_order: true,
      staff: user.staff?,
      filter_old_unread: true,
      admin: user.admin?,
      whisperer: user.whisperer?,
      user: user,
      muted_tag_ids: tag_ids,
      hidden_tag_ids: hidden_tag_ids,
    )
  end

  def self.tags_included_wrapped_sql(sql)
    return <<~SQL if include_tags_in_report?
        WITH tags_included_cte AS (
          #{sql}
        )
        SELECT *, (
          SELECT JSON_AGG(JSON_BUILD_OBJECT('id', tags.id))
          FROM topic_tags
          JOIN tags ON tags.id = topic_tags.tag_id
          WHERE topic_id = tags_included_cte.topic_id
          ) tags
        FROM tags_included_cte
      SQL

    sql
  end

  def self.muted_tag_ids(user)
    TagUser.lookup(user, :muted).pluck(:tag_id)
  end

  def self.report_raw_sql(
    user:,
    muted_tag_ids:,
    hidden_tag_ids: nil,
    topic_id: nil,
    filter_old_unread: false,
    skip_new: false,
    skip_unread: false,
    skip_order: false,
    staff: false,
    admin: false,
    whisperer: false,
    select: nil,
    custom_state_filter: nil,
    additional_join_sql: nil
  )
    unread =
      if skip_unread
        "1=0"
      else
        unread_filter_sql(whisperer: whisperer)
      end

    filter_old_unread_sql =
      if filter_old_unread
        " topics.updated_at >= :user_first_unread_at AND "
      else
        ""
      end

    new =
      if skip_new
        "1=0"
      else
        new_filter_sql
      end

    category_topic_id_column_select =
      if SiteSetting.show_category_definitions_in_topic_lists
        ""
      else
        "c.topic_id AS category_topic_id,"
      end

    select_sql =
      select ||
        "
           DISTINCT topics.id as topic_id,
           u.id as user_id,
           topics.created_at,
           topics.updated_at,
           #{highest_post_number_column_select(whisperer)},
           last_read_post_number,
           c.id as category_id,
           #{category_topic_id_column_select}
           tu.notification_level,
           GREATEST(
              CASE
              WHEN COALESCE(uo.new_topic_duration_minutes, :default_duration) = :always THEN u.created_at
              WHEN COALESCE(uo.new_topic_duration_minutes, :default_duration) = :last_visit THEN COALESCE(
                u.previous_visit_at,u.created_at
              )
              ELSE (:now::timestamp - INTERVAL '1 MINUTE' * COALESCE(uo.new_topic_duration_minutes, :default_duration))
              END, u.created_at, :min_date
           ) AS treat_as_new_topic_start_date"

    category_filter =
      if admin
        ""
      else
        append = "OR u.admin" if !admin
        <<~SQL
          (
           NOT c.read_restricted #{append} OR c.id IN (
              SELECT c2.id FROM categories c2
              JOIN category_groups cg ON cg.category_id = c2.id
              WHERE c2.read_restricted AND (
                cg.group_id IN (SELECT group_id FROM group_users WHERE user_id = :user_id)
                OR cg.group_id = :logged_in_users
              ))
          ) AND
        SQL
      end

    visibility_filter =
      if staff
        ""
      else
        append = "OR u.admin OR u.moderator" if !staff
        "(topics.visible #{append}) AND"
      end

    tags_filter = ""

    if muted_tag_ids.present? &&
         %w[always only_muted].include?(SiteSetting.remove_muted_tags_from_latest)
      existing_tags_sql =
        "(select array_agg(tag_id) from topic_tags where topic_tags.topic_id = topics.id)"
      muted_tags_array_sql = "ARRAY[#{muted_tag_ids.join(",")}]"

      if SiteSetting.remove_muted_tags_from_latest == "always"
        tags_filter = <<~SQL
          NOT (
            COALESCE(#{existing_tags_sql}, ARRAY[]::int[]) && #{muted_tags_array_sql}
          ) AND
        SQL
      else # only muted
        hidden_tag_ids ||= DiscourseTagging.invisible_tag_ids(user&.guardian)
        excluded_tag_ids = (muted_tag_ids + hidden_tag_ids).uniq
        tags_filter = <<~SQL
          NOT (
            COALESCE(#{existing_tags_sql}, ARRAY[]::int[]) && #{muted_tags_array_sql} AND
            #{existing_tags_sql} <@ ARRAY[#{excluded_tag_ids.join(",")}]
          ) AND
        SQL
      end
    end

    exclude_muted_categories =
      # If we're only gathering topics with unread posts, we've already included the condition
      # (topic_users.last_read_post_number < topics.highest_post_number), but the muted categories conditions
      # attempts to exclude rows where (topic_users.last_read_post_number IS NULL) but both can never be true
      if !custom_state_filter && skip_new && !skip_unread
        "1=1"
      else
        <<~SQL
          NOT (
            #{(skip_new && skip_unread) ? "" : "tu.last_read_post_number IS NULL AND"}
            (
              topics.category_id IN (#{CategoryUser.muted_category_ids_query(user, include_direct: true).select("categories.id").to_sql})
              AND tu.notification_level <= #{TopicUser.notification_levels[:regular]}
            )
          )
        SQL
      end

    sql = +<<~SQL
      SELECT #{select_sql}
      FROM topics
      JOIN users u on u.id = :user_id
      JOIN user_options AS uo ON uo.user_id = u.id
      JOIN categories c ON c.id = topics.category_id
      LEFT JOIN topic_users tu ON tu.topic_id = topics.id AND tu.user_id = u.id
      #{skip_new ? "" : "LEFT JOIN dismissed_topic_users ON dismissed_topic_users.topic_id = topics.id AND dismissed_topic_users.user_id = :user_id"}
      #{additional_join_sql}
      WHERE u.id = :user_id AND
            #{filter_old_unread_sql}
            topics.archetype <> 'private_message' AND
            #{custom_state_filter ? custom_state_filter : "((#{unread}) OR (#{new})) AND"}
            #{visibility_filter}
            #{tags_filter}
            topics.deleted_at IS NULL AND
            #{category_filter}
            #{exclude_muted_categories}
    SQL

    sql << " AND topics.id = :topic_id" if topic_id

    sql << " ORDER BY topics.bumped_at DESC" unless skip_order

    sql
  end

  def self.highest_post_number_column_select(whisperer)
    "#{whisperer ? "topics.highest_staff_post_number AS highest_post_number" : "topics.highest_post_number"}"
  end

  def self.publish_read_indicator_on_write(topic_id, last_read_post_number, user_id)
    topic =
      Topic
        .includes(:allowed_groups)
        .select(:highest_post_number, :archetype, :id)
        .find_by(id: topic_id)

    if topic&.private_message?
      groups = read_allowed_groups_of(topic)
      update_topic_list_read_indicator(topic, groups, topic.highest_post_number, user_id, true)
    end
  end

  def self.publish_read_indicator_on_read(topic_id, last_read_post_number, user_id)
    topic =
      Topic
        .includes(:allowed_groups)
        .select(:highest_post_number, :archetype, :id)
        .find_by(id: topic_id)

    if topic&.private_message?
      groups = read_allowed_groups_of(topic)
      post = Post.find_by(topic_id: topic.id, post_number: last_read_post_number)
      trigger_post_read_count_update(post, groups, last_read_post_number, user_id)
      update_topic_list_read_indicator(topic, groups, last_read_post_number, user_id, false)
    end
  end

  def self.read_allowed_groups_of(topic)
    topic
      .allowed_groups
      .joins(:group_users)
      .where(publish_read_state: true)
      .select("ARRAY_AGG(group_users.user_id) AS members", :name, :id)
      .group("groups.id")
  end

  def self.update_topic_list_read_indicator(
    topic,
    groups,
    last_read_post_number,
    user_id,
    write_event
  )
    return unless last_read_post_number == topic.highest_post_number
    message = { topic_id: topic.id, show_indicator: write_event }.as_json
    groups_to_update = []

    groups.each do |group|
      member = group.members.include?(user_id)

      member_writing = write_event && member
      non_member_reading = !write_event && !member
      next if non_member_reading || member_writing

      groups_to_update << group
    end

    return if groups_to_update.empty?
    MessageBus.publish(
      "/private-messages/unread-indicator/#{topic.id}",
      message,
      user_ids: groups_to_update.flat_map(&:members),
    )
  end

  def self.trigger_post_read_count_update(post, groups, last_read_post_number, user_id)
    return if !post
    return if groups.empty?
    opts = { readers_count: post.readers_count }
    post.publish_change_to_clients!(:read, opts)
  end

  def self.report_count_by_type(user, type:)
    tag_ids = muted_tag_ids(user)
    sql =
      report_raw_sql(
        topic_id: nil,
        skip_unread: type == "new",
        skip_new: type == "unread",
        skip_order: true,
        staff: user.staff?,
        admin: user.admin?,
        whisperer: user.whisperer?,
        user: user,
        muted_tag_ids: tag_ids,
      )
    sql = tags_included_wrapped_sql(sql)

    DB.query(
      sql + "\n\n LIMIT :max_topics",
      {
        user_id: user.id,
        topic_id: nil,
        min_new_topic_date: Time.at(SiteSetting.min_new_topics_time).to_datetime,
        max_topics: TopicTrackingState::MAX_TOPICS,
        user_first_unread_at: user.user_stat.first_unread_at,
        logged_in_users: Group::AUTO_GROUPS[:logged_in_users],
      }.merge(treat_as_new_topic_params),
    ).count
  end

  def self.report_totals(user)
    if user.unified_new_enabled?
      { new: report(user).count }
    else
      new = report_count_by_type(user, type: "new")
      unread = report_count_by_type(user, type: "unread")
      { new: new, unread: unread }
    end
  end

  def self.secure_category_group_ids(topic)
    category = topic.category

    return [Group::AUTO_GROUPS[:admins]] if category.nil?

    if category.read_restricted
      ids = [Group::AUTO_GROUPS[:admins]]
      ids.push(*category.secure_group_ids)
      ids.uniq
    else
      nil
    end
  end
  private_class_method :secure_category_group_ids

  # A notification preference stays after the user loses access, so it does not give access.
  def self.restrict_to_audience(scope, user_id_column, topic, whisper:)
    scope = scope.where(user_id_column => User.whisperers.select(:id)) if whisper

    group_ids = secure_category_group_ids(topic)
    return scope if group_ids.nil? || group_ids.include?(Group::AUTO_GROUPS[:logged_in_users])

    scope.where(user_id_column => members_of(group_ids))
  end
  private_class_method :restrict_to_audience

  def self.members_of(group_ids)
    GroupUser.where(group_id: group_ids).select(:user_id)
  end
  private_class_method :members_of

  # Unlisted topics are only announced to users who can see unlisted topics,
  # on top of the restrictions of the category.
  def self.publish_to_topic_audience(channel, message, topic)
    group_ids = secure_category_group_ids(topic)
    return MessageBus.publish(channel, message.as_json, group_ids:) if topic.visible?

    unlisted_group_ids = [Group::AUTO_GROUPS[:staff], Group::AUTO_GROUPS[:trust_level_4]]
    if group_ids.nil? || group_ids.include?(Group::AUTO_GROUPS[:logged_in_users])
      return MessageBus.publish(channel, message.as_json, group_ids: unlisted_group_ids)
    end

    user_ids =
      GroupUser
        .where(group_id: unlisted_group_ids, user_id: members_of(group_ids))
        .distinct
        .pluck(:user_id)
    MessageBus.publish(channel, message.as_json, user_ids:) if user_ids.present?
  end
  private_class_method :publish_to_topic_audience

  # The SQL is spliced into raw queries, so binds must be inlined rather than
  # left as placeholders when prepared statements are enabled.
  def self.where_clause_sql(relation)
    connection = ActiveRecord::Base.connection
    connection.unprepared_statement { connection.to_sql(relation.where_clause.ast) }
  end
  private_class_method :where_clause_sql
end
