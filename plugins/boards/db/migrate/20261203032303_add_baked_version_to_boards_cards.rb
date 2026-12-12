# frozen_string_literal: true
class AddBakedVersionToBoardsCards < ActiveRecord::Migration[8.1]
  def change
    add_column :discourse_kanban_cards, :baked_version, :integer
  end
end
