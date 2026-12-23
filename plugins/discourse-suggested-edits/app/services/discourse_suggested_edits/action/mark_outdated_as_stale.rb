# frozen_string_literal: true

class DiscourseSuggestedEdits::Action::MarkOutdatedAsStale < Service::ActionBase
  option :post

  def call
    return if !pending_suggestions.exists?

    stale_suggestions = SuggestedEdit.transaction { mark_as_stale }
    return if stale_suggestions.blank?

    DiscourseSuggestedEdits::Publisher.publish_post_update(
      post: post,
      resolved_suggestions: stale_suggestions,
    )
  end

  private

  def pending_suggestions
    SuggestedEdit.pending.where(post_id: post.id)
  end

  def mark_as_stale
    current_post = Post.with_deleted.lock.find_by(id: post.id)
    return if !current_post

    outdated = pending_suggestions.includes(:edit_changes).reject { it.based_on?(current_post) }
    pending_suggestions.where(id: outdated).update_all(
      status: SuggestedEdit.statuses[:stale],
      updated_at: Time.zone.now,
    )
    outdated.to_h { [it.id, it.user_id] }
  end
end
