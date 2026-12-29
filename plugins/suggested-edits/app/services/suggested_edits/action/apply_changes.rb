# frozen_string_literal: true

class SuggestedEdits::Action::ApplyChanges < Service::ActionBase
  Conflict = Class.new(StandardError)

  option :suggested_edit
  option :changes
  option :guardian

  delegate :post, to: :suggested_edit, private: true

  # Returns whether the changes were applied. If not, `post.errors` may say why.
  def call
    if !reworded? && suggested_edit.user.silenced?
      post.errors.add(:base, I18n.t("suggested_edits.errors.cannot_apply_as_written"))
      return false
    end

    resolved_suggestions = {}

    # `PostRevisor` publishes the edit once its own transaction is over, so this
    # can't be wrapped in another one. The block runs inside it, with the post locked.
    revised =
      PostRevisor
        .new(post)
        .revise!(
          editor,
          { raw: suggested_edit.raw_with(changes), edit_reason: edit_reason },
          expected_raw: post.raw,
          force_new_version: true,
          keep_existing_draft: true,
          bypass_rate_limiter: !reworded?,
          bypass_slow_mode: !guardian.affected_by_slow_mode?(post.topic),
          bypass_bump: SiteSetting.suggested_edits_silent_accept,
          suggested_edit: true,
        ) { resolved_suggestions = resolve_suggestions }

    return false if !revised

    SuggestedEdits::Publisher.publish_post_update(post:, resolved_suggestions:)
    true
  rescue Conflict
    post.errors.add(:base, I18n.t("suggested_edits.errors.suggestion_changed"))
    false
  end

  private

  # Reworded text is the reviewer's own, so it is held to their posting limits
  # and attributed to them.
  def editor
    reworded? ? guardian.user : suggested_edit.user
  end

  def edit_reason
    if reworded?
      I18n.t("suggested_edits.applied_reworded_reason", username: suggested_edit.user.username)
    else
      I18n.t("suggested_edits.applied_reason", username: guardian.user.username)
    end
  end

  def reworded?
    changes.any?(&:after_text_changed?)
  end

  # Raising is the only way to undo the edit from here: `PostRevisor` ignores a
  # rollback and would still announce it.
  def resolve_suggestions
    current = SuggestedEdit.lock.find(suggested_edit.id)
    raise Conflict if !current.pending? || current.updated_at != suggested_edit.updated_at
    raise Conflict if !allowed?(current)
    raise Conflict if version_taken?

    now = Time.zone.now
    others = SuggestedEdit.pending.where(post_id: post.id).where.not(id: current.id)
    resolved_suggestions = others.lock.pluck(:id, :user_id).to_h
    SuggestedEdit.resolve_pending!(resolved_suggestions.keys, status: :stale, at: now)
    current.update!(status: :applied, applied_by: guardian.user, applied_at: now)

    resolved_suggestions.merge(current.id => current.user_id)
  end

  # A title or tag edit bumps the version too, which `expected_raw` can't detect.
  def version_taken?
    PostRevision.where(post_id: post.id, number: post.version).many?
  end

  def allowed?(current)
    return false if !guardian.can_apply_suggested_edit?(current)
    return guardian.can_reword_suggested_edit?(current) if reworded?

    !current.user.silenced?
  end
end
