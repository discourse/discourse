# frozen_string_literal: true

class SuggestedEdits::Action::MarkOutdatedAsStale < Service::ActionBase
  option :post

  def call
    return if !pending_suggestions.exists?

    stale_suggestions = SuggestedEdit.transaction { mark_as_stale }
    return if stale_suggestions.blank?

    SuggestedEdits::Publisher.publish_post_update(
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
    SuggestedEdit.resolve_pending!(outdated.map(&:id), status: :stale)
    outdated.to_h { [it.id, it.user_id] }
  end
end
