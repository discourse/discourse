# frozen_string_literal: true
class AddPresetIdToWireframeBlockLayoutCompanions < ActiveRecord::Migration[8.1]
  def change
    add_column :wireframe_block_layout_companions, :preset_id, :string, null: false, default: ""
  end
end
