# frozen_string_literal: true

class RemoveSidebarUserNavigation < ActiveRecord::Migration[8.1]
  def up
    execute "DELETE FROM site_settings WHERE name = 'sidebar_user_navigation'"
    execute "DELETE FROM site_setting_groups WHERE name = 'sidebar_user_navigation'"
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
