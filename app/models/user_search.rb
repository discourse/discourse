# frozen_string_literal: true

class UserSearch
  MAX_SIZE_PRIORITY_MENTION = 500

  def initialize(term, opts = {})
    @term = term.downcase
    # escape LIKE wildcards (`_`, `%`, `\`) so the term matches literally
    @term_like = ActiveRecord::Base.sanitize_sql_like(@term) + "%"
    @topic_id = opts[:topic_id]
    @category_id = opts[:category_id]
    # prioritized_user_id is only used for ordering within the topic, it will prioritize this user
    @prioritized_user_id = opts[:prioritized_user_id]
    @topic_allowed_users = opts[:topic_allowed_users]
    @searching_user = opts[:searching_user]
    @guardian = Guardian.new(@searching_user)
    @include_staged_users =
      !!opts[:include_staged_users] &&
        @guardian.can_search_staged_users?(user_directory_search: opts[:user_directory_search])
    @last_seen_users = !!opts[:last_seen_users] && !@include_staged_users
    @limit = opts[:limit] || 20
    @groups = opts[:groups]
    # Callers are responsible for authorizing the users this exposes.
    @user_ids = opts[:user_ids]
    @can_review = opts[:can_review] || false
    @search_custom_fields = opts[:search_custom_fields] || false
    @search_context = opts[:search_context]

    @topic = Topic.find(@topic_id) if @topic_id
    @category = Category.find(@category_id) if @category_id

    @groups&.each { |group| @guardian.ensure_can_see_group_and_members!(group) }
    @guardian.ensure_can_see_category!(@category) if @category
    @guardian.ensure_can_see_topic!(@topic) if @topic
  end

  def scoped_users
    users = User.where(active: true)
    users = users.where(approved: true) if SiteSetting.must_approve_users?
    users = users.where(staged: false) unless @include_staged_users
    users = users.not_suspended unless @guardian.is_staff?
    users = users.where(id: @user_ids) if @user_ids

    if @groups
      users = users.where(id: GroupUser.where(group_id: @groups.map(&:id)).select(:user_id))
    end

    if @can_review
      if SiteSetting.enable_category_group_moderation?
        category_moderator_group_ids =
          Group
            .where(id: CategoryModerationGroup.select(:group_id))
            .visible_groups(@searching_user)
            .members_visible_groups(@searching_user)
            .unscope(:order)
            .select(:id)
        users =
          users.where(
            "users.admin OR users.moderator OR users.id IN (?)",
            GroupUser.where(group_id: category_moderator_group_ids).select(:user_id),
          )
      else
        users = users.merge(User.staff)
      end
    end

    # Only show users who have access to private topic
    if @topic_allowed_users == "true" && @topic&.category&.read_restricted
      users =
        users
          .references(:categories)
          .includes(:secure_categories)
          .where("users.admin OR categories.id = ?", @topic.category_id)

      users = with_observable_category_access(users)
    end

    DiscoursePluginRegistry.apply_modifier(
      :user_search_scoped_users,
      users,
      { search_context: @search_context, category: @category, topic: @topic, guardian: @guardian },
    )
  end

  def filtered_by_term_users
    if @term.blank?
      scoped_users
    elsif @search_custom_fields
      # Directory search: also match searchable custom field values, even with
      # names disabled or `_`, `.`, `-` terms. See `tsvector_filtered_users`.
      tsvector_filtered_users(weight_filter: SiteSetting.enable_names? ? nil : "AC")
    elsif SiteSetting.enable_names? && @term !~ /[_.-]/
      tsvector_filtered_users
    else
      scoped_users.where("username_lower LIKE ?", @term_like)
    end
  end

  def search_ids
    users = Set.new

    # 1. exact username matches
    if @term.present?
      exact_matches = scoped_users.where(username_lower: @term)

      # don't pollute mentions with users who haven't shown up in over a year
      if @topic_id || @category_id
        exact_matches =
          exact_matches.where(
            "NOT #{@guardian.can_see_profile_sql} OR users.last_seen_at > ?",
            1.year.ago,
          )
      end

      exact_matches.limit(@limit).pluck(:id).each { |id| users << id }
    end

    return users.to_a if users.size >= @limit

    # 2. in topic
    if @topic_id
      in_topic =
        filtered_by_term_users.where(
          "users.id IN (SELECT user_id FROM posts WHERE topic_id = ? AND post_type = ? AND deleted_at IS NULL)",
          @topic_id,
          Post.types[:regular],
        )

      in_topic = in_topic.where.not(users: { id: @searching_user.id }) if @searching_user.present?

      if @prioritized_user_id
        in_topic =
          in_topic.order(
            DB.sql_fragment("CASE WHEN users.id = ? THEN 0 ELSE 1 END", @prioritized_user_id),
          )
      end

      in_topic
        .where.not(users: { id: users.to_a })
        .order(last_seen_order)
        .limit(@limit - users.size)
        .pluck(:id)
        .each { |id| users << id }
    end

    return users.to_a if users.size >= @limit

    # 3. in category
    secure_category_id =
      if @category_id
        DB.query_single(<<~SQL, @category_id).first
          SELECT id
            FROM categories
           WHERE read_restricted
             AND id = ?
        SQL
      elsif @topic_id
        DB.query_single(<<~SQL, @topic_id).first
          SELECT id
            FROM categories
           WHERE read_restricted
             AND id IN (SELECT category_id FROM topics WHERE id = ?)
        SQL
      end

    category_users = nil

    if secure_category_id
      category_groups = Group.where(<<~SQL, secure_category_id, MAX_SIZE_PRIORITY_MENTION)
        groups.id IN (
          SELECT group_id
            FROM category_groups
            JOIN groups g ON group_id = g.id
           WHERE category_id = ?
             AND user_count < ?
        )
      SQL

      category_groups =
        category_groups.visible_groups(@searching_user).members_visible_groups(@searching_user)

      category_users = filtered_by_term_users.where(<<~SQL, category_groups.pluck(:id))
          users.id IN (
            SELECT gu.user_id
              FROM group_users gu
             WHERE group_id IN (?)
             LIMIT 200
          )
          SQL

      if @searching_user.present?
        category_users = category_users.where.not(users: { id: @searching_user.id })
      end

      category_users
        .where.not(users: { id: users.to_a })
        .order(last_seen_order)
        .limit(@limit - users.size)
        .pluck(:id)
        .each { |id| users << id }
    end

    return users.to_a if users.size >= @limit

    # 4. global matches
    if @term.present?
      filtered_by_term_users
        .where.not(users: { id: users.to_a })
        .order(last_seen_order)
        .limit(@limit - users.size)
        .pluck(:id)
        .each { |id| users << id }
    end

    return users.to_a if users.size >= @limit

    # 5. last seen users (for search auto-suggestions)
    if @last_seen_users
      scoped_users
        .where.not(users: { id: users.to_a })
        .order(last_seen_order)
        .limit(@limit - users.size)
        .pluck(:id)
        .each { |id| users << id }
    end

    users.to_a
  end

  def search
    ids = search_ids
    ids = DiscoursePluginRegistry.apply_modifier(:user_search_ids, ids)
    return User.none if ids.empty?

    results =
      User.joins(
        "JOIN (SELECT unnest uid, row_number() OVER () AS rn
      FROM unnest('{#{ids.join(",")}}'::int[])
    ) x on uid = users.id",
      ).order("rn")

    results = results.includes(:user_option)
    results = results.includes(:user_status) if SiteSetting.enable_user_status

    results
  end

  private

  # Access to a read-restricted category is granted through group membership,
  # so disclosing everyone who can reach the topic's category would reveal the
  # roster of access groups whose members are hidden. Admins and authors of
  # posts the searching user can see are already observable, and group
  # membership is only disclosed for access groups whose roster the searching
  # user can see.
  def with_observable_category_access(users)
    visible_group_ids =
      Group
        .where(id: CategoryGroup.where(category_id: @topic.category_id).select(:group_id))
        .visible_groups(@searching_user)
        .members_visible_groups(@searching_user)
        .select(:id)

    observable_participant_ids =
      @guardian
        .filter_visible_posts(Post.where(topic_id: @topic.id), topic: @topic)
        .where(post_type: Post.types[:regular])
        .select(:user_id)
        .to_sql

    users.where(<<~SQL, visible_group_ids)
      users.admin
      OR users.id IN (
        SELECT user_id
          FROM group_users
         WHERE group_id IN (?)
      )
      OR users.id IN (#{observable_participant_ids})
    SQL
  end

  def last_seen_order
    Arel.sql(
      "CASE WHEN #{@guardian.can_see_profile_sql} THEN users.last_seen_at END DESC NULLS LAST, users.id ASC",
    )
  end

  # Filters `scoped_users` by matching `@term` against the `user_search_data`
  # tsvector (A = username, B = name, C = searchable custom fields). Pass
  # `weight_filter: "AC"` to skip the name (B) weight when names are disabled,
  # mirroring `Search#user_search`. Usernames match via the A weight; the
  # `simple` config tokenises the query the same way it indexed the username, so
  # no separate `username_lower LIKE` clause is needed (see `Search#user_search`).
  def tsvector_filtered_users(weight_filter: nil)
    query = Search.ts_query(term: @term, ts_config: "simple", weight_filter:)

    scoped_users
      .includes(:user_search_data)
      .references(:user_search_data)
      .where("user_search_data.search_data @@ #{query}")
      .order(DB.sql_fragment("CASE WHEN username_lower LIKE ? THEN 0 ELSE 1 END ASC", @term_like))
  end
end
