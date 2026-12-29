# frozen_string_literal: true

class AddDescriptionModeToCategories < ActiveRecord::Migration[8.1]
  def change
    add_column :categories, :description_mode, :integer, default: 0, null: false
    add_column :categories, :simple_description, :text
  end
end
