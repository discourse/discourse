# frozen_string_literal: true

class MemberOnboarding::ItemSerializer < ApplicationSerializer
  attributes :id, *MemberOnboarding::Item::EDITABLE_FIELDS.map(&:to_sym)

  MemberOnboarding::Item::EDITABLE_FIELDS.each do |field|
    define_method(field) { object.resolved(field) }
  end
end
