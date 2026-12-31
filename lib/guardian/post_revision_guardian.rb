# frozen_string_literal: true

# mixin for all Guardian methods dealing with post_revisions permissions
module PostRevisionGuardian
  def can_see_post_revision?(post_revision)
    return false unless post_revision
    return false if post_revision.hidden && !can_view_hidden_post_revisions?

    can_view_edit_history?(post_revision.post)
  end

  def can_hide_post_revision?(post_revision)
    is_staff?
  end

  def can_permanently_delete_post_revisions?
    is_staff? && SiteSetting.can_permanently_delete
  end

  def can_show_post_revision?(post_revision)
    is_staff?
  end

  def can_unlist_post_revision?(post_revision)
    is_staff?
  end

  def can_relist_post_revision?(post_revision)
    is_staff?
  end

  def can_view_post_version?(post, version)
    can_view_hidden_post_revisions? ||
      !PostRevision.where(post_id: post.id, hidden: true, number: ..version).exists?
  end

  def can_view_post_raw_revision?(post_revision)
    return false unless can_see_post_revision?(post_revision)
    return true if can_view_hidden_post_revisions?

    post = post_revision.post
    can_view_post_version?(post, post_revision.number + 1) &&
      !PostRevision.field_displaced_by_hidden?(
        post_id: post.id,
        after_number: post_revision.number,
        field: "raw",
      )
  end

  def can_view_hidden_post_revisions?
    is_staff?
  end

  def can_navigate_unlisted_post_revisions?
    is_staff?
  end
end
