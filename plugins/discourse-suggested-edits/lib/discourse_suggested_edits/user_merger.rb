# frozen_string_literal: true

module DiscourseSuggestedEdits
  class UserMerger
    def self.merge(source_user, target_user)
      clashing_post_ids =
        SuggestedEdit.transaction do
          withdraw_clashing(source_user, target_user).tap do
            SuggestedEdit.where(user_id: source_user.id).update_all(user_id: target_user.id)
            SuggestedEdit.where(applied_by_id: source_user.id).update_all(
              applied_by_id: target_user.id,
            )
          end
        end

      return if !SiteSetting.suggested_edits_enabled

      Post
        .where(id: clashing_post_ids)
        .find_each { |post| Publisher.publish_post_update(post: post) }
    end

    # A user can only have one pending suggestion per post.
    def self.withdraw_clashing(source_user, target_user)
      clashing =
        SuggestedEdit
          .pending
          .lock
          .where(user_id: source_user.id)
          .where(post_id: SuggestedEdit.pending.where(user_id: target_user.id).select(:post_id))
          .pluck(:id, :post_id)
          .to_h

      SuggestedEdit.where(id: clashing.keys).update_all(
        status: SuggestedEdit.statuses[:withdrawn],
        updated_at: Time.zone.now,
      )
      clashing.values
    end
    private_class_method :withdraw_clashing
  end
end
