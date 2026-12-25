# frozen_string_literal: true

class DiscourseSuggestedEdits::ApplySuggestion
  include Service::Base

  params do
    attribute :suggestion_id, :integer
    attribute :accepted_change_ids, :array
    attribute :change_overrides

    validates :suggestion_id, presence: true
    validate :accepted_change_ids_are_present
    validate :change_overrides_are_text

    def change_ids
      accepted_change_ids.map(&:to_i).uniq
    end

    def overrides
      change_overrides.to_h.transform_keys { it.to_s.to_i }
    end

    private

    def accepted_change_ids_are_present
      raw_value = @attributes["accepted_change_ids"]&.value_before_type_cast
      if !raw_value.is_a?(Array)
        errors.add(:base, I18n.t("discourse_suggested_edits.errors.invalid_selected_changes"))
      elsif raw_value.empty?
        errors.add(:base, I18n.t("discourse_suggested_edits.errors.no_selected_changes"))
      end
    end

    def change_overrides_are_text
      return if change_overrides.blank?
      return if change_overrides.is_a?(Hash) && change_overrides.values.all?(String)

      errors.add(:base, I18n.t("discourse_suggested_edits.errors.invalid_selected_changes"))
    end
  end

  model :suggested_edit
  policy :can_apply_suggested_edit
  policy :can_reword_changes
  policy :suggestion_is_pending
  only_if(:post_has_changed) { step :mark_outdated_as_stale }
  policy :suggestion_is_current
  model :accepted_changes
  step :reword_changes
  policy :post_would_change
  step :apply_changes

  private

  def fetch_suggested_edit(params:, guardian:)
    suggested_edit = SuggestedEdit.includes(:post, :user).find_by(id: params.suggestion_id)
    return if suggested_edit.blank? || !guardian.can_see?(suggested_edit.post)

    suggested_edit
  end

  def can_apply_suggested_edit(guardian:, suggested_edit:)
    guardian.can_apply_suggested_edit?(suggested_edit)
  end

  def can_reword_changes(guardian:, suggested_edit:, params:)
    params.change_overrides.blank? || guardian.can_reword_suggested_edit?(suggested_edit)
  end

  def suggestion_is_pending(suggested_edit:)
    suggested_edit.pending?
  end

  def post_has_changed(suggested_edit:)
    !suggested_edit.based_on?(suggested_edit.post)
  end

  def mark_outdated_as_stale(suggested_edit:)
    DiscourseSuggestedEdits::Action::MarkOutdatedAsStale.call(post: suggested_edit.post)
    suggested_edit.reload
  end

  def suggestion_is_current(suggested_edit:)
    suggested_edit.pending?
  end

  def fetch_accepted_changes(suggested_edit:, params:)
    changes = suggested_edit.edit_changes.where(id: params.change_ids).to_a
    changes if changes.size == params.change_ids.size
  end

  def reword_changes(accepted_changes:, params:)
    overrides = params.overrides
    accepted_changes.each do |change|
      change.after_text = overrides.fetch(change.id, change.after_text)
    end
  end

  def post_would_change(suggested_edit:, accepted_changes:)
    suggested_edit.raw_with(accepted_changes).strip != suggested_edit.post.raw.strip
  end

  def apply_changes(suggested_edit:, accepted_changes:, guardian:)
    applied =
      DiscourseSuggestedEdits::Action::ApplyChanges.call(
        suggested_edit:,
        changes: accepted_changes,
        guardian:,
      )
    return if applied

    # Revising also normalizes whitespace, so it can turn out to change nothing.
    fail!(
      suggested_edit.post.errors.full_messages.first ||
        I18n.t("discourse_suggested_edits.errors.no_changes"),
    )
  end
end
