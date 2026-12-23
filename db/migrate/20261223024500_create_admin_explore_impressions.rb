# frozen_string_literal: true

class CreateAdminExploreImpressions < ActiveRecord::Migration[8.1]
  def change
    create_table :admin_explore_impressions do |t|
      t.integer :user_id, null: false
      t.string :suggestion, null: false, limit: 100
      t.integer :seen_count, null: false, default: 0
      t.datetime :clicked_at
      t.timestamps
    end

    add_index :admin_explore_impressions, %i[user_id suggestion], unique: true
  end
end
