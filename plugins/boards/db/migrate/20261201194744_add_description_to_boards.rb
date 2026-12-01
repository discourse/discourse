# frozen_string_literal: true
class AddDescriptionToBoards < ActiveRecord::Migration[8.1]
  def change
    add_column :discourse_kanban_boards, :description_raw, :text
    add_column :discourse_kanban_boards, :description_cooked, :text
  end
end
