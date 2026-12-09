# frozen_string_literal: true

class MemberOnboarding::ChecklistSerializer < ApplicationSerializer
  attributes :revision, :unmodified_seed_ids

  has_many :items, serializer: MemberOnboarding::ItemSerializer, embed: :objects
  has_many :suggestions, serializer: MemberOnboarding::ItemSerializer, embed: :objects
end
