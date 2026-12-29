# frozen_string_literal: true

class CreateDiscourseSolvedCategorySettings < ActiveRecord::Migration[8.1]
  def change
    create_table :discourse_solved_category_settings do |t|
      t.integer :category_id, null: false
      t.boolean :enable_accepted_answers, default: false, null: false
      t.boolean :notify_on_staff_accept_solved, default: false, null: false
      t.boolean :empty_box_on_unsolved, default: false, null: false
      t.boolean :shared_issues_enabled, default: true, null: false
      t.integer :auto_close_hours, default: 0, null: false
      t.timestamps
    end

    add_index :discourse_solved_category_settings, :category_id, unique: true
  end
end
