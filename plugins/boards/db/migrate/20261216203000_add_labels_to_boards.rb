# frozen_string_literal: true

class AddLabelsToBoards < ActiveRecord::Migration[8.1]
  def change
    add_column :discourse_kanban_boards, :labels, :jsonb, null: false, default: []
  end
end
