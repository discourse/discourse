# frozen_string_literal: true

require "migration/column_dropper"

class RemoveUserTips < ActiveRecord::Migration[8.1]
  DROPPED_COLUMNS = { user_options: %i[seen_popups] }

  def up
    execute "DELETE FROM site_settings WHERE name = 'enable_user_tips'"
    execute "DELETE FROM site_setting_groups WHERE name = 'enable_user_tips'"

    DROPPED_COLUMNS.each { |table, columns| Migration::ColumnDropper.execute_drop(table, columns) }
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
