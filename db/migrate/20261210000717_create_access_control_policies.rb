# frozen_string_literal: true

class CreateAccessControlPolicies < ActiveRecord::Migration[8.1]
  def change
    create_table :access_control_policies, primary_key: %i[target_type target_id] do |t|
      t.string :target_type, null: false
      t.bigint :target_id, null: false
      t.boolean :apply_to_children, null: false, default: false
    end
  end
end
