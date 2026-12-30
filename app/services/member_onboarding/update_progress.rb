# frozen_string_literal: true

class MemberOnboarding::UpdateProgress
  include Service::Base

  params do
    attribute :clicked_item_id, :integer
    attribute :item_id, :integer
    attribute :completed, :boolean
    attribute :minimized, :boolean
    attribute :dismissed, :boolean

    validates :completed, inclusion: { in: [true, false] }, if: :item_id
  end

  model :user
  policy :member_onboarding_enabled
  model :checklist
  policy :items_exist

  transaction do
    model :state, :lock_state
    model :progress, :build_progress
    step :record_progress
  end

  private

  def fetch_user(guardian:)
    guardian.user
  end

  def member_onboarding_enabled(user:)
    user.upcoming_change_enabled?(:enable_member_onboarding)
  end

  def fetch_checklist
    MemberOnboarding::Checklist.load
  end

  def items_exist(params:, checklist:)
    [params.clicked_item_id, params.item_id].compact.all? { |id| checklist.find_item(id) }
  end

  def lock_state(user:)
    MemberOnboarding::UserState.lock.find_or_create_by!(user:)
  end

  def build_progress(checklist:, state:)
    MemberOnboarding::Progress.new(checklist, state)
  end

  def record_progress(params:, progress:)
    progress.record!(**params)
  end
end
