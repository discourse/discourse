# frozen_string_literal: true

class CopyDocumentationSiteSettings < ActiveRecord::Migration[8.0]
  def up
    execute <<~SQL
      WITH renamed_settings (old_name, new_name) AS (
        VALUES
          ('doc_categories_enabled', 'documentation_enabled'),
          ('doc_categories_docs_legacy_enabled', 'documentation_docs_legacy_enabled'),
          ('doc_categories_simple_mode', 'documentation_simple_mode'),
          ('doc_categories_index_editor', 'documentation_index_editor'),
          ('doc_categories_homepage', 'documentation_homepage')
      ),
      copied_settings AS (
        INSERT INTO site_settings (name, data_type, value, created_at, updated_at)
        SELECT renamed_settings.new_name, site_settings.data_type, site_settings.value,
               site_settings.created_at, site_settings.updated_at
        FROM site_settings
        JOIN renamed_settings ON renamed_settings.old_name = site_settings.name
        ON CONFLICT (name) DO NOTHING
      )
      INSERT INTO site_setting_groups (name, group_ids, created_at, updated_at)
      SELECT renamed_settings.new_name, site_setting_groups.group_ids,
             site_setting_groups.created_at, site_setting_groups.updated_at
      FROM site_setting_groups
      JOIN renamed_settings ON renamed_settings.old_name = site_setting_groups.name
      ON CONFLICT (name) DO NOTHING
    SQL
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
