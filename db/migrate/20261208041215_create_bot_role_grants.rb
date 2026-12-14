# frozen_string_literal: true

class CreateBotRoleGrants < ActiveRecord::Migration[8.1]
  def change
    create_table :bot_role_grants do |t|
      t.integer :user_id, null: false
      t.integer :role, null: false
      t.integer :granted_by_id, null: false
      t.string :timeframe, null: false
      t.datetime :expires_at
      t.timestamps

      t.index %i[user_id role], unique: true
      t.index :expires_at, where: "expires_at IS NOT NULL"
      t.check_constraint "user_id <= 0 AND user_id <> -1", name: "bot_role_grants_eligible_id"
    end
  end
end
