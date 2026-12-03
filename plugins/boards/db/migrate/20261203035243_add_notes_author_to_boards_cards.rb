# frozen_string_literal: true

class AddNotesAuthorToBoardsCards < ActiveRecord::Migration[8.1]
  def change
    add_column :discourse_kanban_cards, :notes_author_id, :integer
  end
end
