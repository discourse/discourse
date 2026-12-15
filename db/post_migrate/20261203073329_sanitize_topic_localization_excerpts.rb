# frozen_string_literal: true

class SanitizeTopicLocalizationExcerpts < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  BATCH_SIZE = 1_000

  def up
    last_id = 0

    loop do
      ids = DB.query_single(<<~SQL, last_id:, batch_size: BATCH_SIZE)
        SELECT id FROM topic_localizations
        WHERE id > :last_id AND excerpt LIKE '%<%'
        ORDER BY id LIMIT :batch_size
      SQL
      break if ids.empty?

      # cooked excerpts can contain hashtag icon spans and their closing tags
      DB.exec(<<~SQL, ids:)
        UPDATE topic_localizations
        SET excerpt = replace(replace(excerpt, '<', '&lt;'), '>', '&gt;')
        WHERE id IN (:ids)
          AND excerpt !~ '^([^<]*<span class="hashtag-icon-placeholder"></span>[^<]*(</span>)?)+[^<]*$'
      SQL

      last_id = ids.last
    end
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
