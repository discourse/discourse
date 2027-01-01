# frozen_string_literal: true

class CreateAdminFavoritePages < ActiveRecord::Migration[8.1]
  def change
    create_table :admin_favorite_pages do |t|
      t.integer :user_id, null: false
      t.string :url, null: false, limit: 1000
      t.string :title, null: false, limit: 200
      t.string :icon, null: false, default: "", limit: 50
      t.integer :position, null: false, default: 0
      t.timestamps
    end

    add_index :admin_favorite_pages, %i[user_id url], unique: true
  end
end
