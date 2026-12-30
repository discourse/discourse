# frozen_string_literal: true

#mixin for all guardian methods dealing with topic permissions
module TopicGuardian
  def can_remove_allowed_users?(topic, target_user = nil)
    is_staff? ||
      (is_my_own?(topic) && @user.has_trust_level?(TrustLevel[2]) && can_see_topic?(topic)) ||
      (topic.allowed_users.count > 1 && topic.user != target_user && !!is_me?(target_user))
  end

  def can_review_topic?(topic)
    return false if anonymous? || topic.nil?
    return true if is_staff?
    return false if !can_see_topic?(topic)

    is_category_group_moderator?(topic.category)
  end

  def can_moderate_topic?(topic)
    return false if anonymous? || topic.nil?
    return true if is_staff?

    can_perform_action_available_to_group_moderators?(topic)
  end

  def can_create_shared_draft?
    SiteSetting.shared_drafts_enabled? && can_see_shared_draft?
  end

  def can_see_shared_draft?
    @user.in_any_groups?(SiteSetting.shared_drafts_allowed_groups_map)
  end

  def can_create_whisper?
    @user.whisperer?
  end

  def can_see_whispers?(_topic = nil)
    @user.whisperer?
  end

  def can_publish_topic?(topic, category)
    can_see_shared_draft? && can_see?(topic) && can_create_topic_on_category?(category)
  end

  # Creating Methods
  def can_create_topic?(parent)
    is_staff? ||
      (
        user && user.in_any_groups?(SiteSetting.create_topic_allowed_groups_map) &&
          can_create_post?(parent) && Category.topic_create_allowed(self).any?
      )
  end

  def can_create_topic_on_category?(category)
    # allow for category to be a number as well
    category_id = Category === category ? category.id : category

    can_create_topic?(nil) &&
      (!category || Category.topic_create_allowed(self).where(id: category_id).count == 1)
  end

  def can_set_topic_timer?(topic = nil)
    return false if anonymous? || is_silenced?
    return true if @user.is_system_user?
    return false if topic && !can_see_topic?(topic)
    return true if is_staff?

    @user.in_any_groups?(SiteSetting.topic_timers_allowed_groups_map)
  end

  def can_move_topic_to_category?(category)
    category =
      (
        if Category === category
          category
        else
          Category.find(category || SiteSetting.uncategorized_category_id)
        end
      )

    return true if is_admin?
    return false if !can_see_category?(category)

    is_staff? ||
      (can_create_topic_on_category?(category) && !topic_posting_review_required?(category))
  end

  def can_create_post_on_topic?(topic)
    # No users can create posts on deleted topics
    return false if topic.blank?
    return false if topic.trashed?
    return true if is_admin?

    trusted =
      (authenticated? && user.has_trust_level?(TrustLevel[4])) || is_moderator? ||
        can_perform_action_available_to_group_moderators?(topic)

    (!(topic.closed? || topic.archived?) || trusted) && can_create_post?(topic)
  end

  # Editing Method
  def can_edit_topic?(topic)
    return false if Discourse.static_doc_topic_ids.include?(topic.id) && !is_admin?
    return false unless can_see?(topic)

    first_post = topic.first_post

    return false if first_post&.locked? && !is_staff?

    return true if is_admin?
    return true if is_moderator? && can_create_post?(topic)
    return true if is_category_group_moderator?(topic.category)

    # can't edit topics in secured categories where you don't have permission to create topics
    # except for a tiny edge case where the topic is uncategorized and you are trying
    # to fix it but uncategorized is disabled
    if SiteSetting.allow_uncategorized_topics ||
         topic.category_id != SiteSetting.uncategorized_category_id
      return false if !can_create_topic_on_category?(topic.category)
    end

    # Editing a shared draft.
    if !topic.archived && !topic.private_message? &&
         topic.category_id == SiteSetting.shared_drafts_category.to_i &&
         can_see_category?(topic.category) && can_see_shared_draft? && can_create_post?(topic)
      return true
    end

    if is_in_edit_post_groups? && topic.archived && !topic.private_message? &&
         can_create_post?(topic)
      return true
    end

    if is_in_edit_topic_groups? && !topic.archived && !topic.private_message? &&
         can_create_post?(topic)
      return true
    end

    return false if topic.archived

    is_my_own?(topic) && !topic.edit_time_limit_expired?(user) && !first_post&.locked? &&
      (!first_post&.hidden? || can_edit_hidden_post?(first_post))
  end

  def is_in_edit_topic_groups?
    SiteSetting.edit_all_topic_groups.present? &&
      user.in_any_groups?(SiteSetting.edit_all_topic_groups.to_s.split("|").map(&:to_i))
  end

  def can_recover_topic?(topic)
    return false if topic.blank?
    return false if !is_staff? && !can_see_topic?(topic, false)

    if is_category_group_moderator?(topic.category) || can_delete_all_posts_and_topics?
      topic.deleted_at?
    else
      original_post = topic.first_post_with_deleted
      return true if can_recover_own_soft_deleted_post?(original_post)
      return false if original_post&.trashed? && !can_see_deleted_post?(original_post)

      can_recover_post?(original_post)
    end
  end

  def can_delete_topic?(topic)
    return false if topic.trashed?
    return false if topic.is_category_topic?
    return false if Discourse.static_doc_topic_ids.include?(topic.id)
    return true if is_category_group_moderator?(topic.category) && can_see_topic?(topic)
    return true if can_delete_all_posts_and_topics?

    is_my_own?(topic) && can_see_topic?(topic) && can_delete_own_topic?(topic)
  end

  def can_permanently_delete_topic?(topic)
    return false if !SiteSetting.can_permanently_delete
    return false if !topic

    # Ensure that all posts (including small actions) are at least soft
    # deleted.
    return false if topic.posts_count > 0

    # All other posts that were deleted still must be permanently deleted
    # before the topic can be deleted with the exception of small action
    # posts that will be deleted right before the topic is.
    return false if topic.deletable_posts_count > 1

    return false if !is_admin? || !can_see_topic?(topic)
    return false if !topic.deleted_at
    if topic.deleted_by_id == @user.id && topic.deleted_at >= Post::PERMANENT_DELETE_TIMER.ago
      return false
    end
    true
  end

  def can_toggle_topic_visibility?(topic)
    can_moderate?(topic) || can_perform_action_available_to_group_moderators?(topic)
  end

  def can_create_unlisted_topic?(topic, has_topic_embed = false)
    can_toggle_topic_visibility?(topic) || has_topic_embed
  end

  def can_convert_topic?(topic)
    return false if topic.blank?
    return false if topic.trashed?
    return false if topic.is_category_topic?
    return true if is_admin?
    return false if !@user.in_any_groups?(SiteSetting.personal_message_enabled_groups_map)
    is_moderator? && can_create_post?(topic)
  end

  def can_reply_as_new_topic?(topic)
    authenticated? && topic && @user.has_trust_level?(TrustLevel[1])
  end

  def can_see_own_soft_deleted_topic?(topic)
    return false unless topic&.trashed?
    return false unless in_own_content_deletion_group?
    return false unless is_my_own?(topic)
    return false unless topic.deleted_by_id == user.id

    first_post = topic.first_post_with_deleted

    first_post&.trashed? && first_post.user_id == user.id && first_post.deleted_by_id == user.id &&
      first_post.custom_fields[PostDestroyer::IMMEDIATELY_WITHDRAWN]
  end

  def can_see_deleted_topics?(category)
    is_category_group_moderator?(category) || can_delete_all_posts_and_topics?
  end

  # Accepts an array of `Topic#id` and returns an array of `Topic#id` which the user can see.
  def can_see_topic_ids(topic_ids: [], hide_deleted: true)
    topic_ids = topic_ids.compact

    return topic_ids if is_admin? && !SiteSetting.suppress_secured_categories_from_admin
    return [] if topic_ids.blank?

    visible_topic_scope(
      Topic.unscoped.where(id: topic_ids),
      deleted: hide_deleted ? :visible : :include,
    ).pluck(:id)
  end

  def visible_topic_scope(scope, deleted: :visible)
    return scope if is_admin? && !SiteSetting.suppress_secured_categories_from_admin

    if deleted == :visible && !can_delete_all_posts_and_topics?
      visible = scope.where(deleted_at: nil)
      if in_own_content_deletion_group?
        withdrawn_topic_ids =
          Post
            .with_deleted
            .where(post_number: 1, user_id: user.id, deleted_by_id: user.id)
            .where.not(deleted_at: nil)
            .where(
              id:
                PostCustomField.where(name: PostDestroyer::IMMEDIATELY_WITHDRAWN).select(:post_id),
            )
            .select(:topic_id)

        visible =
          visible.or(scope.where(user_id: user.id, deleted_by_id: user.id, id: withdrawn_topic_ids))
      end
      if category_group_moderation_allowed?
        visible = visible.or(scope.where(category_id: category_group_moderator_scope.select(:id)))
      end
      scope = visible
    end

    regular_topics = secured_regular_topic_scope(scope)
    regular_topics = regular_topics.where(<<~SQL) if !can_see_shared_draft?
        NOT EXISTS (SELECT 1 FROM shared_drafts WHERE shared_drafts.topic_id = topics.id)
      SQL
    return regular_topics if !authenticated?

    regular_topics.or(private_message_topic_scope(scope))
  end

  def can_see_topic?(topic, hide_deleted = true)
    return false unless topic
    return true if is_admin? && !SiteSetting.suppress_secured_categories_from_admin
    if hide_deleted && topic.deleted_at && !can_see_deleted_topics?(topic.category)
      return false unless can_see_own_soft_deleted_topic?(topic)
    end

    if topic.private_message?
      return authenticated? && topic.all_allowed_users.where(id: @user.id).exists?
    end

    return false if topic.shared_draft && !can_see_shared_draft?

    category = topic.category
    can_see_category?(category) &&
      (
        !category.read_restricted || !is_staged? || secure_category_ids.include?(category.id) ||
          is_my_own?(topic)
      )
  end

  def can_see_unlisted_topics?
    is_staff? || @user.has_trust_level?(TrustLevel[4])
  end

  # Unlisted topics stay readable by direct link, so `can_see_topic?` ignores `visible`.
  # Use this instead whenever a topic is offered to a user who did not ask for it by id
  # (lists, feeds, data attached to other records).
  def can_discover_topic?(topic)
    return false if !can_see_topic?(topic)
    topic.visible? || can_see_unlisted_topics? || is_my_own?(topic)
  end

  # Accepts an array of `Topic#id` and returns an array of `Topic#id` which the user can discover.
  def can_discover_topic_ids(topic_ids: [])
    topic_ids = topic_ids.compact
    return [] if topic_ids.blank?

    discoverable_topic_scope(Topic.unscoped.where(id: topic_ids)).pluck(:id)
  end

  # Applies the rules of `can_discover_topic?` to a topic scope, including the rules
  # of `can_see_topic?`, without removing the caller's conditions.
  def discoverable_topic_scope(scope)
    scope = visible_topic_scope(scope)
    return scope if can_see_unlisted_topics?

    listed = scope.where(visible: true)
    authenticated? ? listed.or(scope.where(user_id: @user.id)) : listed
  end

  def filter_allowed_categories(records, category_id_column: "topics.category_id")
    return records if is_admin? && !SiteSetting.suppress_secured_categories_from_admin

    records =
      if allowed_category_ids.size == 0
        records.where("topics.category_id IS NULL")
      else
        records.where(
          "topics.category_id IS NULL or #{category_id_column} IN (?)",
          allowed_category_ids,
        )
      end

    records.references(:categories)
  end

  def can_edit_featured_link?(category_id)
    return false unless SiteSetting.topic_featured_link_enabled
    return false if @user.trust_level == TrustLevel.levels[:newuser]
    Category.where(
      id: category_id || SiteSetting.uncategorized_category_id,
      topic_featured_link_allowed: true,
    ).exists?
  end

  def can_update_bumped_at?
    is_staff? || @user.has_trust_level?(TrustLevel[4])
  end

  def can_banner_topic?(topic)
    topic && authenticated? && !topic.private_message? && !topic.category_missing? &&
      !topic.category&.read_restricted? && is_staff?
  end

  def can_change_archetype?(topic, new_archetype)
    return true if new_archetype == topic.archetype
    return false if !Archetype.exists?(new_archetype)
    if new_archetype == Archetype.banner || topic.archetype == Archetype.banner
      return can_banner_topic?(topic)
    end
    if new_archetype == Archetype.private_message || topic.private_message?
      return can_convert_topic?(topic)
    end
    true
  end

  def can_edit_tags?(topic)
    return false unless can_tag_topics?
    return false if topic.private_message? && !can_tag_pms?
    return true if can_edit_topic?(topic)

    if topic&.first_post&.wiki &&
         @user.in_any_groups?(SiteSetting.edit_wiki_post_allowed_groups_map)
      return can_edit_post?(topic.first_post)
    end

    false
  end

  def can_perform_action_available_to_group_moderators?(topic)
    return false if anonymous? || topic.nil?
    return true if is_staff?
    return false if !can_see_topic?(topic)
    return true if @user.has_trust_level?(TrustLevel[4])

    is_category_group_moderator?(topic.category)
  end
  alias can_archive_topic? can_perform_action_available_to_group_moderators?
  alias can_close_topic? can_perform_action_available_to_group_moderators?
  alias can_open_topic? can_perform_action_available_to_group_moderators?
  alias can_split_merge_topic? can_perform_action_available_to_group_moderators?
  alias can_edit_staff_notes? can_perform_action_available_to_group_moderators?
  alias can_pin_unpin_topic? can_perform_action_available_to_group_moderators?

  def can_move_posts?(topic)
    return false if is_silenced?
    return false unless can_perform_action_available_to_group_moderators?(topic)
    return false unless can_see_topic?(topic)
    return false if topic.archetype == "private_message" && !is_staff?
    return true if is_staff? || is_category_group_moderator?(topic.category)

    can_create_post?(topic)
  end

  def affected_by_slow_mode?(topic)
    authenticated? && topic&.slow_mode_seconds.to_i > 0 && @user.human? && !is_staff?
  end

  def can_reply_in_slow_mode?(topic)
    return true if topic.blank? || topic.slow_mode_seconds.to_i <= 0
    return true if is_staff? || (authenticated? && !@user.human?)

    allowed_group_ids = topic.topic_slow_mode&.allowed_group_ids
    return true if allowed_group_ids.blank?

    authenticated? && @user.in_any_groups?(allowed_group_ids)
  end

  def slow_mode_prevents_reply?(topic)
    return false if topic.blank? || topic.trashed?
    return false if can_reply_in_slow_mode?(topic)
    return false if !can_see?(topic)

    trusted =
      (authenticated? && user.has_trust_level?(TrustLevel[4])) || is_moderator? ||
        can_perform_action_available_to_group_moderators?(topic)

    (!(topic.closed? || topic.archived?) || trusted) &&
      can_create_post_in_topic?(topic, ignore_slow_mode: true)
  end

  def private_message_topic_scope(scope)
    scope = scope.private_messages
    allowed = scope.allowed_to_user(user)
    return allowed if !is_moderator?

    flagged_pm_topic_ids = @flagged_pm_topic_ids ||= Topic.has_flag_scope.select(:topic_id)
    allowed.or(scope.where(subtype: TopicSubtype.moderator_warning)).or(
      scope.where(id: flagged_pm_topic_ids),
    )
  end

  private

  def can_delete_own_topic?(topic)
    topic.posts_count <= 1 && topic.created_at? && topic.created_at > 24.hours.ago
  end

  def secured_regular_topic_scope(scope)
    secured_scope = Topic.unscoped.secured(self)

    # Staged users are allowed to see their own topics in read restricted categories when Category#email_in and
    # Category#email_in_allow_strangers has been configured.
    if is_staged?
      sql = <<~SQL
      topics.id IN (
        SELECT
          topics.id
        FROM topics
        INNER JOIN categories ON categories.id = topics.category_id
        WHERE categories.read_restricted
        AND NULLIF(BTRIM(categories.email_in, :email_whitespace), '') IS NOT NULL
        AND categories.email_in_allow_strangers
        AND topics.user_id = :user_id
      )
      SQL

      secured_scope =
        secured_scope.or(
          Topic.unscoped.where(sql, user_id: user.id, email_whitespace: " \t\r\n\f\v"),
        )
    end

    scope.listable_topics.merge(secured_scope)
  end
end
