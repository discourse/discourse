# frozen_string_literal: true

class AccessControlPolicy < ActiveRecord::Base
  belongs_to :target, polymorphic: true

  def self.applies_to_children?(target)
    where(target:, apply_to_children: true).exists?
  end

  def self.set_propagation!(target, apply_to_children)
    if apply_to_children
      upsert(
        { target_type: target.class.polymorphic_name, target_id: target.id, apply_to_children: },
      )
    else
      where(target:).delete_all
    end
  end
end

# == Schema Information
#
# Table name: access_control_policies
#
#  apply_to_children :boolean          default(FALSE), not null
#  target_type       :string           not null, primary key
#  target_id         :bigint           not null, primary key
#
