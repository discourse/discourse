# frozen_string_literal: true

class SuggestedEdit < ActiveRecord::Base
  belongs_to :post
  belongs_to :user
  belongs_to :applied_by, class_name: "User", optional: true
  has_many :upload_references, as: :target, dependent: :delete_all
  has_many :edit_changes,
           -> { order(:position) },
           class_name: "SuggestedEditChange",
           inverse_of: :suggested_edit,
           dependent: :destroy

  enum :status, { pending: 0, applied: 1, dismissed: 2, stale: 3, withdrawn: 4 }

  scope :pending, -> { where(status: statuses[:pending]) }
  scope :reviewable_by,
        ->(guardian) do
          next none if guardian.anonymous?
          next all if guardian.can_review_suggested_edits_in_topic_list?

          joins(:post).where(posts: { user_id: guardian.user.id })
        end

  validates :raw_suggestion, presence: true
  validates :base_post_version, presence: true
  validate :single_pending_suggestion_per_user, if: :pending?

  after_save do
    if saved_change_to_raw_suggestion? || saved_change_to_status?
      upload_ids = pending? ? Upload.extract_upload_ids(raw_suggestion) : []
      UploadReference.ensure_exist!(target: self, upload_ids:)
    end
  end

  # Bulk updates skip the callback that releases a suggestion's uploads.
  def self.resolve_pending!(ids, status:, at: Time.zone.now)
    return if ids.empty?

    transaction do
      pending.where(id: ids).update_all(status:, updated_at: at)
      UploadReference.where(target_type: name, target_id: ids).delete_all
    end
  end

  def self.pending_counts_by_topic(topic_ids)
    counts =
      pending
        .joins(:post)
        .where(posts: { topic_id: topic_ids, post_number: 1 })
        .group("posts.topic_id")
        .count
    counts.default = 0
    counts
  end

  # A grace-period edit changes the raw without bumping the version, so the
  # changes must also rebuild the suggestion exactly from the post's raw.
  def based_on?(post)
    return false if post.version != base_post_version

    SuggestedEdits::ChangeApplier.call(raw: post.raw, changes: edit_changes.to_a) == raw_suggestion
  rescue SuggestedEdits::ChangeApplier::MismatchError
    false
  end

  def raw_with(changes)
    SuggestedEdits::ChangeApplier.call(raw: post.raw, changes: changes)
  end

  # Applying a suggestion also updates the post's other suggestions, so the post
  # is always locked first to avoid deadlocks.
  def lock_with_post!
    post.lock!
    lock!
  end

  def replace_changes!
    edit_changes.delete_all
    edit_changes.insert_all!(
      SuggestedEdits::ChangeExtractor.call(original_raw: post.raw, new_raw: raw_suggestion),
    )
    edit_changes.reset
  end

  private

  def single_pending_suggestion_per_user
    relation = self.class.pending.where(post_id: post_id, user_id: user_id)
    relation = relation.where.not(id: id) if persisted?

    return unless relation.exists?

    errors.add(:base, I18n.t("suggested_edits.errors.already_pending"))
  end
end

# == Schema Information
#
# Table name: suggested_edits
#
#  id                :bigint           not null, primary key
#  applied_at        :datetime
#  base_post_version :integer          not null
#  raw_suggestion    :text             not null
#  reason            :text
#  status            :integer          default("pending"), not null
#  created_at        :datetime         not null
#  updated_at        :datetime         not null
#  applied_by_id     :bigint
#  post_id           :bigint           not null
#  user_id           :bigint           not null
#
# Indexes
#
#  idx_pending_suggested_edits_on_post_user     (post_id,user_id) UNIQUE WHERE (status = 0)
#  index_suggested_edits_on_post_id_and_status  (post_id,status)
#  index_suggested_edits_on_status              (status)
#  index_suggested_edits_on_user_id             (user_id)
#
# Foreign Keys
#
#  fk_rails_...  (applied_by_id => users.id) ON DELETE => nullify
#  fk_rails_...  (post_id => posts.id) ON DELETE => cascade
#  fk_rails_...  (user_id => users.id)
#
