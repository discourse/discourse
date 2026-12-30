# frozen_string_literal: true

class MemberOnboarding::MemberChecklistSerializer < ApplicationSerializer
  attributes :completed_ids, :minimized, :dismissed, :seen

  has_many :items, serializer: MemberOnboarding::ItemSerializer, embed: :objects

  def minimized
    object.state.minimized
  end

  def dismissed
    object.state.dismissed_at.present?
  end

  def seen
    object.state.seen_at.present?
  end
end
