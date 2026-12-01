# frozen_string_literal: true

class AddCookedNotesToBoardsCards < ActiveRecord::Migration[8.1]
  def change
    add_column :discourse_kanban_cards, :cooked_notes, :text
  end
end
