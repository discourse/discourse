# frozen_string_literal: true
class CreateMemberOnboardingTables < ActiveRecord::Migration[8.1]
  def change
    create_table :member_onboarding_items do |t|
      t.string :seed_key, limit: 50
      t.integer :position
      t.string :title, limit: 120
      t.string :description, limit: 1000
      t.string :link_type, limit: 20
      t.string :url, limit: 2048
      t.string :button_text, limit: 80
      t.timestamps
    end

    add_index :member_onboarding_items, :seed_key, unique: true, where: "seed_key IS NOT NULL"

    create_table :member_onboarding_user_states do |t|
      t.bigint :user_id, null: false
      t.datetime :seen_at
      t.boolean :minimized, null: false, default: false
      t.datetime :dismissed_at
      t.datetime :completed_at
      t.datetime :clicked_all_at
      t.timestamps
    end

    add_index :member_onboarding_user_states, :user_id, unique: true
    add_index :member_onboarding_user_states, :seen_at

    create_table :member_onboarding_user_items do |t|
      t.bigint :user_id, null: false
      t.bigint :item_id, null: false
      t.datetime :completed_at
      t.datetime :first_completed_at
      t.datetime :first_clicked_at
      t.timestamps
    end

    add_index :member_onboarding_user_items, %i[user_id item_id], unique: true
    add_index :member_onboarding_user_items, :item_id
  end
end
