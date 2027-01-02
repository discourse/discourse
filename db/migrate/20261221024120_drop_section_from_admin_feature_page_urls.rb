# frozen_string_literal: true

# Spike: feature URLs dropped their section segment
# (/admin/features/:section/:item → /admin/features/:item). Favorites and
# History saved before keep the new URL, so they match the pages they are.
class DropSectionFromAdminFeaturePageUrls < ActiveRecord::Migration[8.1]
  SECTIONS = %w[
    advanced
    ai
    analytics
    appearance
    community
    developers
    integrations
    login-and-authentication
    members
    moderation
    monetization
    site
    spaces
  ]

  # Moderation's feature was "moderation" before it became
  # "flags-and-moderation".
  RENAMES = [
    ["^/admin/features/moderation/moderation(?=[/?#]|$)", "/admin/features/flags-and-moderation"],
  ]

  TABLES = %w[admin_favorite_pages admin_page_visits]

  def up
    rules = RENAMES + [["^/admin/features/(#{SECTIONS.join("|")})/(?=[^/?#])", "/admin/features/"]]

    rules.each do |pattern, replacement|
      # A page already saved by its new URL keeps that favorite, and of a
      # page saved under two old URLs, the first one stays.
      DB.exec(<<~SQL, pattern:, replacement:)
        DELETE FROM admin_favorite_pages saved
        USING admin_favorite_pages kept
        WHERE saved.url ~ :pattern
          AND kept.user_id = saved.user_id
          AND kept.id <> saved.id
          AND (
            kept.url = regexp_replace(saved.url, :pattern, :replacement)
            OR (
              kept.url ~ :pattern
              AND kept.id < saved.id
              AND regexp_replace(kept.url, :pattern, :replacement) =
                regexp_replace(saved.url, :pattern, :replacement)
            )
          )
      SQL

      TABLES.each { |table| DB.exec(<<~SQL, pattern:, replacement:) }
          UPDATE #{table}
          SET url = regexp_replace(url, :pattern, :replacement)
          WHERE url ~ :pattern
        SQL
    end
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
