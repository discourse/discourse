# frozen_string_literal: true

# Spike: /admin/features/:feature shows a feature's tabs as cards. The
# favorites every admin starts with opened the first tab there, so they name
# it now, as pages starred since then do.
class NameTheTabOfSeededAdminFavorites < ActiveRecord::Migration[8.1]
  TABS = {
    "/admin/features/dashboard" => "/admin/features/dashboard/highlights",
    "/admin/features/review" => "/admin/features/review/queue",
  }

  def up
    TABS.each do |from, to|
      DB.exec(<<~SQL, from:, to:)
        DELETE FROM admin_favorite_pages saved
        USING admin_favorite_pages kept
        WHERE saved.url = :from
          AND kept.url = :to
          AND kept.user_id = saved.user_id
      SQL
      DB.exec("UPDATE admin_favorite_pages SET url = :to WHERE url = :from", from:, to:)
      # What each admin was offered, so removed ones don't come back.
      DB.exec(<<~SQL, from: "#{from}(?=,|$)", to:)
        UPDATE user_custom_fields
        SET value = regexp_replace(value, :from, :to)
        WHERE name = 'admin_favorites_seeded' AND value ~ :from
      SQL
    end
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
