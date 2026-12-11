# frozen_string_literal: true

class Notification::Feed
  MAX_COUNTED = 400
  OPTIMIZATION_FENCE = 0
  MAX_ID_DIGITS = 18
  READ_STATES = { read: true, unread: false }.freeze
  CHAT_TYPES = %i[
    chat_mention
    chat_message
    chat_invitation
    chat_group_mention
    chat_quoted
    chat_watched_thread
  ].freeze
  CHAT_NOTIFICATION_MODES = %i[all none without_thread_content].freeze

  Page = Data.define(:notifications, :cursor)

  def self.data_id(key)
    "substring(notifications.data::jsonb->>'#{key}' FROM '^[0-9]{1,#{MAX_ID_DIGITS}}$')::bigint"
  end

  def self.exists(relation)
    "EXISTS (#{relation.select("1").offset(OPTIMIZATION_FENCE).to_sql})"
  end

  class Counts
    def initialize(rows)
      @rows = rows
      @unread = rows.reject(&:read)
    end

    def types
      return if full?

      seen_types
    end

    def seen_types
      @rows.map(&:notification_type).uniq
    end

    def newest_id
      @rows.map(&:newest_id).max
    end

    def grouped
      @unread.group_by(&:notification_type).transform_values { |rows| rows.sum(&:count) }
    end

    def high_priority
      sum(&:high_priority)
    end

    def unseen(except_type: nil)
      [
        sum { |row| row.unseen && row.notification_type != except_type },
        User.max_unread_notifications,
      ].min
    end

    def unseen_low_priority
      [sum { |row| row.unseen && !row.high_priority }, User.max_unread_notifications].min
    end

    def unseen_of_type(type)
      sum { |row| row.unseen && row.notification_type == type }
    end

    private

    def sum
      @unread.sum { |row| yield(row) ? row.count : 0 }
    end

    def full?
      @rows
        .partition { |row| row.high_priority && !row.read }
        .any? { |window| window.sum(&:count) >= MAX_COUNTED }
    end
  end

  def initialize(user, viewer: nil)
    @user = user
    @guardians = [user.guardian]
    @guardians << viewer if viewer && viewer.user&.id != user.id
  end

  def notifications(types: nil, state: nil)
    list = Notification.where(user_id: @user.id).where(visible)
    list = list.where(notification_type: types) if types.present?
    list = list.where(read: READ_STATES.fetch(state)) if state

    list
  end

  def menu(limit:, types: nil, state: nil)
    list = notifications(types:, state:).includes(:topic).limit(limit)
    return list.prioritized.to_a if types.present?

    list.prioritized(Notification.like_types).to_a
  end

  def page(limit:, before: nil, state: nil, types: nil)
    list = notifications(types:, state:).includes(:topic).order(created_at: :desc, id: :desc)
    list = list.where("(notifications.created_at, notifications.id) < (?, ?)", *before) if before
    list = yield(list) if block_given?

    rows = list.limit(limit + 1).to_a
    last = rows[limit - 1] if limit.positive? && rows.size > limit

    Page.new(rows.first(limit), last && [last.created_at, last.id])
  end

  def recent(
    limit: 50,
    include_private_messages: false,
    chat_notifications: :without_thread_content,
    include_moderation: false,
    requester_only: false
  )
    limit = Discourse::Utils.exact_integer(limit)
    raise Discourse::InvalidParameters unless limit&.between?(1, 100)
    raise Discourse::InvalidParameters if CHAT_NOTIFICATION_MODES.exclude?(chat_notifications)

    reviewables =
      recent_reviewables(
        include_moderation:,
        include_private_messages:,
        chat_notifications:,
        requester_only:,
      )
    page =
      page(limit:) do |list|
        list = filter_reviewable_notifications(list, reviewables) if requester_only
        if chat_notifications == :none
          list =
            list.where.not(notification_type: Notification.types.values_at(*CHAT_TYPES).compact)
          list =
            list.where(
              "notifications.notification_type <> ? OR (notifications.data::jsonb->>'bookmarkable_type') IS DISTINCT FROM ?",
              Notification.types[:bookmark_reminder],
              BookmarkQuery::CHAT_BOOKMARKABLE_TYPE,
            )
        elsif chat_notifications == :without_thread_content
          list = list.where.not(notification_type: Notification.types[:chat_watched_thread])
        end
        if include_private_messages
          next requester_only ? filter_private_message_notifications(list) : list
        end

        list
          .where.not(notification_type: Notification.types[:group_message_summary])
          .left_joins(:topic)
          .where("topics.id IS NULL OR topics.archetype <> ?", Archetype.private_message)
      end
    notifications = page.notifications
    return Notification.populate_acting_user(notifications) if requester_only

    reviewable_ids =
      notifications
        .filter_map do |notification|
          notification.data_hash[:reviewable_id].to_i if notification.reviewable_mention?
        end
        .uniq
    if reviewable_ids.present?
      allowed = reviewables.where(id: reviewable_ids).pluck(:id).to_set
      notifications =
        notifications.reject do |notification|
          notification.reviewable_mention? &&
            !allowed.include?(notification.data_hash[:reviewable_id].to_i)
        end
    end
    Notification.populate_acting_user(notifications)
  end

  def counts
    @counts ||= Counts.new(counted_rows)
  end

  def types
    @types ||= counts.types || (counts.seen_types | every_type(excluding: counts.seen_types))
  end

  private

  def filter_private_message_notifications(list)
    member_groups = GroupUser.where(user_id: @user.id).select(:group_id)
    member_topics = Topic.private_messages_for_user(@user).select(:id)
    list
      .where(
        unless_type(:group_message_summary, "#{data_id("group_id")} IN (#{member_groups.to_sql})"),
      )
      .left_joins(:topic)
      .where(
        "topics.id IS NULL OR topics.archetype <> ? OR topics.id IN (#{member_topics.to_sql})",
        Archetype.private_message,
      )
  end

  def filter_reviewable_notifications(list, reviewables)
    eligible = reviewables.where("reviewables.id = #{data_id("reviewable_id")}")
    list.where(
      unless_type(
        :mentioned,
        "NULLIF(notifications.data::jsonb->>'reviewable_id', '') IS NULL OR #{exists(eligible)}",
      ),
    )
  end

  def recent_reviewables(
    include_moderation:,
    include_private_messages:,
    chat_notifications:,
    requester_only:
  )
    return Reviewable.none unless include_moderation

    reviewables = Reviewable.all
    reviewables = reviewables.where.not(type: "ReviewableChatMessage") if chat_notifications ==
      :none
    return reviewables if include_private_messages && !requester_only

    denied_topics = Topic.with_deleted.private_messages
    if include_private_messages
      member_topics = Topic.with_deleted.private_messages_for_user(@user).select(:id)
      denied_topics = denied_topics.where.not(id: member_topics)
    end
    reviewables.where("topic_id IS NULL OR topic_id NOT IN (?)", denied_topics.select(:id))
  end

  delegate :exists, :data_id, to: :class, private: true

  def every_type(excluding: [])
    by_type =
      Notification
        .where(user_id: @user.id)
        .group(:notification_type)
        .select("notification_type, ARRAY_AGG(id) AS ids")
    by_type = by_type.where.not(notification_type: excluding) if excluding.present?
    visible_of_type = Notification.where("notifications.id = ANY (types.ids)").where(visible)

    DB.query_single(<<~SQL)
      SELECT types.notification_type
      FROM (#{by_type.to_sql}) types
      WHERE #{exists(visible_of_type)}
    SQL
  end

  def counted_rows
    return [] if !Notification.exists?(user_id: @user.id)

    window =
      notifications
        .where(
          "(notifications.high_priority AND NOT notifications.read) = windows.unread_high_priority",
        )
        .prioritized
        .limit(MAX_COUNTED)

    DB.query(<<~SQL)
      SELECT notification_type, high_priority, read, id > #{@user.seen_notification_id.to_i} AS unseen,
             COUNT(*) AS count, MAX(id) AS newest_id
      FROM (VALUES (TRUE), (FALSE)) windows (unread_high_priority)
      CROSS JOIN LATERAL (#{window.to_sql}) visible
      GROUP BY 1, 2, 3, 4
    SQL
  end

  def visible
    @visible ||= [
      *@guardians.flat_map do |guardian|
        [
          visible_topic(guardian),
          visible_reviewable(guardian),
          visible_group_inbox(guardian),
          visible_bookmark(guardian),
        ]
      end,
      *registered_rules,
      visible_badge,
      visible_like,
    ].compact.join(" AND ")
  end

  def visible_topic(guardian)
    topics =
      guardian.visible_topic_scope(
        Topic.unscoped.where("topics.id = notifications.topic_id").where(deleted_at: nil),
      )

    posts =
      Post.unscoped.where(
        "posts.topic_id = topics.id AND posts.post_number = notifications.post_number",
      )
    covered_posts = Post.unscoped.where(<<~SQL)
      posts.topic_id = topics.id
      AND posts.post_number > notifications.post_number
      AND posts.id <= #{data_id("original_post_id")}
    SQL
    visible_posts = guardian.filter_visible_posts_without_topic_check(posts)
    visible_covered_posts = guardian.filter_visible_posts_without_topic_check(covered_posts)
    topics = topics.where(<<~SQL)
      notifications.post_number IS NULL
      OR #{exists(visible_posts)}
      OR NOT #{exists(posts)}
      OR (
        notifications.notification_type IN (#{PostAlerter::COLLAPSED_NOTIFICATION_TYPES.join(", ")})
        AND #{exists(visible_covered_posts)}
      )
    SQL

    "(notifications.topic_id IS NULL OR #{exists(topics)})"
  end

  def visible_reviewable(guardian)
    reviewable =
      if guardian.can_see_review_queue?
        reviewables =
          Reviewable
            .viewable_by(guardian.user, preload: false)
            .reorder(nil)
            .where("reviewables.id = #{data_id("reviewable_id")}")

        exists(reviewables)
      else
        "FALSE"
      end

    unless_type(
      :mentioned,
      "NULLIF(notifications.data::jsonb->>'reviewable_id', '') IS NULL OR #{reviewable}",
    )
  end

  def visible_group_inbox(guardian)
    return if guardian.is_admin?

    memberships = GroupUser.where(user_id: guardian.user&.id)
    if !guardian.user&.in_any_groups?(SiteSetting.personal_message_enabled_groups_map)
      memberships = memberships.where(group_id: Group::AUTO_GROUPS[:moderators])
    end

    unless_type(
      :group_message_summary,
      "#{data_id("group_id")} IN (#{memberships.select(:group_id).to_sql})",
    )
  end

  def visible_bookmark(guardian)
    vouched =
      Bookmark.registered_bookmarkables.filter_map do |bookmarkable|
        next if !(bookmarked = bookmarkable.visible_scope(guardian))

        bookmarked =
          bookmarked.where("#{bookmarkable.table_name}.id = #{data_id("bookmarkable_id")}")
        type = Notification.connection.quote(bookmarkable.model.polymorphic_name)

        "(notifications.data::jsonb->>'bookmarkable_type' = #{type} AND #{exists(bookmarked)})"
      end

    unless_type(:bookmark_reminder, ["notifications.topic_id IS NOT NULL", *vouched].join(" OR "))
  end

  def visible_badge
    badge =
      if SiteSetting.enable_badges
        "#{data_id("badge_id")} IN (#{Badge.enabled.select(:id).to_sql})"
      else
        "FALSE"
      end

    unless_type(:granted_badge, badge)
  end

  def registered_rules
    DiscoursePluginRegistry.notification_visibility_rules.flat_map do |registered|
      registered => { plugin:, types:, rule: }
      next [unless_type(types, "FALSE")] if !plugin.enabled?

      @guardians.map { |guardian| unless_type(types, rule.call(guardian).presence || "FALSE") }
    end
  end

  def visible_like
    return if !@user.user_option&.likes_notifications_disabled?

    "notifications.notification_type NOT IN (#{Notification.like_types.join(", ")})"
  end

  def unless_type(types, condition)
    types = Notification.types.values_at(*types).join(", ")

    "(notifications.notification_type NOT IN (#{types}) OR #{condition})"
  end
end
