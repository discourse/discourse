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
    step :save_item_progress
    step :save_state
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
    user.association(:member_onboarding_user_state).target =
      MemberOnboarding::UserState.lock.find_or_create_by!(user:)
  end

  def save_item_progress(params:, user:)
    now = Time.zone.now
    user_items = user.member_onboarding_user_items

    if params.item_id
      user_item = user_items.find_or_initialize_by(item_id: params.item_id)
      user_item.toggle(params.completed, now)
      user_item.save!
    end

    if params.clicked_item_id
      user_item = user_items.find_or_initialize_by(item_id: params.clicked_item_id)
      user_item.click(now)
      user_item.save!
    end
  end

  def save_state(params:, user:, checklist:, state:)
    now = Time.zone.now
    item_ids = checklist.items.map(&:id)
    user_items = user.member_onboarding_user_items.where(item_id: item_ids).to_a

    state.seen_at ||= now if item_ids.present? && state.dismissed_at.nil?
    state.minimized = params.minimized if !params.minimized.nil?
    state.dismissed_at =
      params.dismissed ? state.dismissed_at || now : nil if !params.dismissed.nil?

    if item_ids.present?
      if user_items.count(&:completed_at) == item_ids.size
        state.completed_at ||= now
        state.dismissed_at ||= now if params.completed
      end
      state.clicked_all_at ||= now if user_items.count(&:first_clicked_at) == item_ids.size
    end

    state.save!
  end
end
