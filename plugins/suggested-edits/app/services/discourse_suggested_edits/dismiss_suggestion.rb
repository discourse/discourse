# frozen_string_literal: true

module DiscourseSuggestedEdits
  class DismissSuggestion
    include Service::Base

    params do
      attribute :suggestion_id, :integer

      validates :suggestion_id, presence: true
    end

    model :suggested_edit
    policy :can_see_post

    transaction do
      step :lock_records
      policy :can_review_suggested_edit
      policy :suggestion_is_unresolved
      step :dismiss
    end

    step :publish_update

    private

    def fetch_suggested_edit(params:)
      SuggestedEdit.includes(:post).find_by(id: params.suggestion_id)
    end

    def can_see_post(guardian:, suggested_edit:)
      guardian.can_see?(suggested_edit.post)
    end

    def can_review_suggested_edit(guardian:, suggested_edit:)
      guardian.can_review_suggested_edit?(suggested_edit)
    end

    def lock_records(suggested_edit:)
      suggested_edit.lock_with_post!
    end

    def suggestion_is_unresolved(suggested_edit:)
      suggested_edit.pending? || suggested_edit.stale?
    end

    def dismiss(suggested_edit:)
      suggested_edit.update!(status: :dismissed)
    end

    def publish_update(suggested_edit:)
      DiscourseSuggestedEdits::Publisher.publish_post_update(
        post: suggested_edit.post,
        resolved_suggestions: {
          suggested_edit.id => suggested_edit.user_id,
        },
      )
    end
  end
end
