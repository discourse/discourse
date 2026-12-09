# frozen_string_literal: true

class MemberOnboarding::UpdateProgress
  include Service::Base

  params do
    attribute :seen, :boolean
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
  lock(:user) { transaction { step :update_progress } }
  model :progress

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

  def update_progress(params:, user:, checklist:)
    now = Time.zone.now
    item_ids = checklist.items.map(&:id)
    state = user.member_onboarding_user_state || user.build_member_onboarding_user_state
    user_items = user.member_onboarding_user_items.where(item_id: item_ids).index_by(&:item_id)
    user_item = ->(id) { user_items[id] ||= user.member_onboarding_user_items.build(item_id: id) }

    state.seen_at ||= now if params.seen && item_ids.present? && state.dismissed_at.nil?

    if params.item_id
      item = user_item.(params.item_id)
      item.completed_at = params.completed ? now : nil
      item.first_completed_at ||= now if params.completed
      item.save!
    end

    if params.clicked_item_id
      item = user_item.(params.clicked_item_id)
      item.first_clicked_at ||= now
      item.save!
    end

    state.minimized = params.minimized if !params.minimized.nil?
    state.dismissed_at =
      params.dismissed ? state.dismissed_at || now : nil if !params.dismissed.nil?

    if item_ids.present? && item_ids.all? { |id| user_items[id]&.completed_at }
      state.completed_at ||= now
      state.dismissed_at ||= now if params.completed
    end
    if item_ids.present? && item_ids.all? { |id| user_items[id]&.first_clicked_at }
      state.clicked_all_at ||= now
    end

    state.save!
  end

  def fetch_progress(user:, checklist:)
    checklist.as_member_json(user)
  end
end
