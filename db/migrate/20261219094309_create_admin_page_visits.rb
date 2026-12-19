# frozen_string_literal: true

class CreateAdminPageVisits < ActiveRecord::Migration[8.1]
  def change
    create_table :admin_page_visits do |t|
      t.integer :user_id, null: false
      t.string :url, null: false, limit: 1000
      t.string :title, null: false, limit: 200
      t.string :icon, null: false, default: "", limit: 50
      t.timestamps
    end

    add_index :admin_page_visits, %i[user_id created_at]
  end
end
