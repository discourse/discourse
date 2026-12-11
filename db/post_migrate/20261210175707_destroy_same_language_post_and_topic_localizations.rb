# frozen_string_literal: true

class DestroySameLanguagePostAndTopicLocalizations < ActiveRecord::Migration[8.0]
  def up
    execute <<~SQL
      WITH deleted AS (
        DELETE FROM post_localizations pl
        USING posts p
        WHERE p.id = pl.post_id
          AND p.locale IS NOT NULL
          AND split_part(lower(replace(pl.locale, '-', '_')), '_', 1) =
              split_part(lower(replace(p.locale, '-', '_')), '_', 1)
        RETURNING pl.id
      )
      DELETE FROM upload_references ur
      USING deleted
      WHERE ur.target_type = 'PostLocalization'
        AND ur.target_id = deleted.id
    SQL

    execute <<~SQL
      DELETE FROM topic_localizations tl
      USING topics t
      WHERE t.id = tl.topic_id
        AND t.locale IS NOT NULL
        AND split_part(lower(replace(tl.locale, '-', '_')), '_', 1) =
            split_part(lower(replace(t.locale, '-', '_')), '_', 1)
    SQL
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
