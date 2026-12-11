# frozen_string_literal: true

class KeepPatreonApiV1ForExistingSites < ActiveRecord::Migration[8.1]
  def up
    # The default changed from v1 to v2. Sites already holding (v1) Patreon
    # credentials keep v1 explicitly, so the admin problem check tells them to
    # migrate instead of their sync silently switching to v2 with v1 credentials.
    execute <<~SQL
      INSERT INTO site_settings (name, data_type, value, created_at, updated_at)
      SELECT 'patreon_api_version', 7, '1', NOW(), NOW()
      WHERE EXISTS (
        SELECT 1
        FROM site_settings
        WHERE name IN ('patreon_client_id', 'patreon_creator_access_token')
          AND value <> ''
      )
      AND NOT EXISTS (
        SELECT 1 FROM site_settings WHERE name = 'patreon_api_version'
      )
    SQL
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
