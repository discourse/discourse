# frozen_string_literal: true

class AddRunCountToDataExplorerQueryVersions < ActiveRecord::Migration[8.1]
  def change
    add_column :data_explorer_query_versions, :run_count, :integer, default: 0, null: false
  end
end
