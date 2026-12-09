# frozen_string_literal: true

class MemberOnboarding::MemberChecklistSerializer < ApplicationSerializer
  attributes :completed_ids, :minimized, :dismissed, :seen

  has_many :items, serializer: MemberOnboarding::ItemSerializer, embed: :objects

  def completed_ids
    object.items.map(&:id) & scope.user.member_onboarding_user_items.completed.pluck(:item_id)
  end

  def minimized
    state&.minimized || false
  end

  def dismissed
    state&.dismissed_at.present?
  end

  def seen
    state&.seen_at.present?
  end

  private

  def state
    scope.user.member_onboarding_user_state
  end
end
