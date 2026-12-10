# frozen_string_literal: true

class DropAccessControlPolicies < ActiveRecord::Migration[8.1]
  def up
    drop_table :access_control_policies
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
