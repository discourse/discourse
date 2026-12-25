# frozen_string_literal: true

class DiscourseSuggestedEdits::CreateSuggestion
  include Service::Base

  params do
    attribute :post_id, :integer
    attribute :raw, :string
    attribute :original_text, :string
    attribute :reason, :string

    validates :post_id, presence: true
    validates :raw, presence: true
  end

  model :post

  transaction do
    step :lock_post
    policy :can_suggest_edit
    step :validate_payload
    step :ensure_post_unchanged
    step :ensure_raw_changed
    model :suggested_edit, :create_suggested_edit
    step :store_changes
  end

  step :publish_update

  private

  def fetch_post(params:, guardian:)
    post = Post.find_by(id: params.post_id)
    return if post.blank? || !guardian.can_see?(post)

    post
  end

  def can_suggest_edit(guardian:, post:)
    guardian.can_suggest_edit?(post)
  end

  def validate_payload(params:)
    payload = DiscourseSuggestedEdits::PayloadValidator.new(raw: params.raw, reason: params.reason)
    return if payload.valid?

    fail!(payload.errors.full_messages.first)
  end

  def lock_post(post:)
    post.lock!
  end

  def ensure_post_unchanged(post:, params:)
    return if params.original_text.blank? || params.original_text == post.raw

    fail!(I18n.t("discourse_suggested_edits.errors.post_changed"))
  end

  def ensure_raw_changed(post:, params:)
    return if params.raw.strip != post.raw.strip

    fail!(I18n.t("discourse_suggested_edits.errors.no_changes"))
  end

  def create_suggested_edit(post:, guardian:, params:)
    SuggestedEdit.create(
      post: post,
      user: guardian.user,
      raw_suggestion: params.raw,
      base_post_version: post.version,
      status: :pending,
      reason: params.reason,
    )
  end

  def store_changes(suggested_edit:)
    suggested_edit.replace_changes!
  end

  def publish_update(post:)
    DiscourseSuggestedEdits::Publisher.publish_post_update(post: post)
  end
end
