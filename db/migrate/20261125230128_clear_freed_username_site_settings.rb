# frozen_string_literal: true

class ClearFreedUsernameSiteSettings < ActiveRecord::Migration[8.1]
  # A setting naming a user that no longer exists lets a new account claim it. Blank behaves like a
  # missing user, whereas some defaults (e.g. "system") would grant more than the admin chose.
  def up
    # data_type 15 is the username setting type
    execute <<~SQL
      UPDATE site_settings
      SET value = '', updated_at = NOW()
      WHERE data_type = 15
        AND value <> ''
        AND NOT EXISTS (
          SELECT 1 FROM users WHERE users.username_lower = LOWER(site_settings.value)
        )
    SQL
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
