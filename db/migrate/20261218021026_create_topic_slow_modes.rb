# frozen_string_literal: true

class CreateTopicSlowModes < ActiveRecord::Migration[8.1]
  def change
    create_table :topic_slow_modes do |t|
      t.bigint :topic_id, null: false
      t.integer :allowed_group_ids, array: true, default: [], null: false
      t.text :notice
      t.text :cooked_notice
      t.timestamps
    end

    add_index :topic_slow_modes, :topic_id, unique: true
  end
end
