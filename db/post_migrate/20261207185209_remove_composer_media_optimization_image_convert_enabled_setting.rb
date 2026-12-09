# frozen_string_literal: true

class RemoveComposerMediaOptimizationImageConvertEnabledSetting < ActiveRecord::Migration[8.1]
  def up
    execute(<<~SQL)
      DELETE FROM site_settings WHERE name = 'composer_media_optimization_image_convert_enabled'
    SQL

    execute(<<~SQL)
      DELETE FROM site_setting_groups WHERE name = 'composer_media_optimization_image_convert_enabled'
    SQL
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
