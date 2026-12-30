# frozen_string_literal: true
class AllowMultipleTopicGroupAssignments < ActiveRecord::Migration[8.0]
  disable_ddl_transaction!

  def up
    remove_index :assignments,
                 name: "index_assignments_on_topic_group",
                 if_exists: true,
                 algorithm: :concurrently
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
