# frozen_string_literal: true

class CreateDataExplorerQueryVersions < ActiveRecord::Migration[8.0]
  def change
    create_table :data_explorer_query_versions do |t|
      t.bigint :query_id, null: false
      t.integer :version_number, null: false
      t.string :name
      t.text :description
      t.text :sql, null: false
      t.integer :user_id
      t.datetime :created_at, null: false
    end

    add_index :data_explorer_query_versions,
              %i[query_id version_number],
              unique: true,
              name: "idx_data_explorer_query_versions_on_query_version"
  end
end
