# frozen_string_literal: true

class Notification::Feed
  MAX_COUNTED = 400
  COUNT_BATCH_SIZE = 200
  OPTIMIZATION_FENCE = 0
  MAX_ID_DIGITS = 18
  READ_STATES = { read: true, unread: false }.freeze

  Page = Data.define(:notifications, :cursor)
  CountedRow = Data.define(:notification_type, :high_priority, :read, :unseen, :count, :newest_id)

  Rule =
    Data.define(:types, :condition) do
      def applies_to?(type)
        types.nil? || types.include?(type)
      end

      def to_sql
        return condition if types.nil?

        "(notifications.notification_type NOT IN (#{types.join(", ")}) OR #{condition})"
      end
    end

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

  def counts
    @counts ||= Counts.new(counted_rows)
  end

  def types
    @types ||= counts.types || (counts.seen_types | every_type(excluding: counts.seen_types))
  end

  private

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
    seen_id = @user.seen_notification_id.to_i

    [true, false].flat_map { |unread_high_priority| newest_visible(unread_high_priority:) }
      .group_by { |id, type, high_priority, read| [type, high_priority, read, id > seen_id] }
      .map { |key, rows| CountedRow.new(*key, rows.size, rows.map(&:first).max) }
  end

  # Checking every rule on hundreds of rows in a single statement makes its
  # estimated cost so high that Postgres JIT compiles it, which can take seconds
  # for a query that runs in milliseconds. Small queries stay under that threshold.
  def newest_visible(unread_high_priority:)
    candidates =
      Notification
        .where(user_id: @user.id)
        .where("(notifications.high_priority AND NOT notifications.read) = ?", unread_high_priority)
        .prioritized
        .order(id: :desc)
        .limit(COUNT_BATCH_SIZE)
    rows = []

    0.step(by: COUNT_BATCH_SIZE) do |offset|
      batch = candidates.offset(offset).pluck(:id, :notification_type, :high_priority, :read)
      rows |= select_visible(batch) if batch.present?
      break if batch.size < COUNT_BATCH_SIZE || rows.size >= MAX_COUNTED
    end

    rows.first(MAX_COUNTED)
  end

  def select_visible(rows)
    rules.reduce(rows) do |remaining, rule|
      checked_ids = remaining.filter_map { |id, type| id if rule.applies_to?(type) }
      next remaining if checked_ids.empty?

      hidden_ids =
        checked_ids - Notification.where(id: checked_ids).where(rule.condition).pluck(:id)
      remaining.reject { |id,| hidden_ids.include?(id) }
    end
  end

  def visible
    @visible ||= rules.map(&:to_sql).join(" AND ")
  end

  def rules
    @rules ||= [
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
    ].compact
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

    Rule.new(types: nil, condition: "(notifications.topic_id IS NULL OR #{exists(topics)})")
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

    Rule.new(types: Notification.like_types, condition: "FALSE")
  end

  def unless_type(types, condition)
    Rule.new(types: Notification.types.values_at(*types), condition:)
  end
end
