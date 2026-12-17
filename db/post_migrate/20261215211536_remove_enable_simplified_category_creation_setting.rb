# frozen_string_literal: true

class RemoveEnableSimplifiedCategoryCreationSetting < ActiveRecord::Migration[8.1]
  def up
    execute(<<~SQL)
      DELETE FROM site_settings WHERE name = 'enable_simplified_category_creation'
    SQL

    execute(<<~SQL)
      DELETE FROM site_setting_groups WHERE name = 'enable_simplified_category_creation'
    SQL
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
