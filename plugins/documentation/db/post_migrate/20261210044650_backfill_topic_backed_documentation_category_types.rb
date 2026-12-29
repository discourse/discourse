# frozen_string_literal: true

class BackfillTopicBackedDocumentationCategoryTypes < ActiveRecord::Migration[8.0]
  def up
    # Take the same category lock as type configuration before inserting missing markers.
    category_ids = DB.query_single(<<~SQL)
      SELECT categories.id
      FROM categories
      JOIN doc_categories_indexes indexes ON indexes.category_id = categories.id
      JOIN topics ON topics.id = indexes.index_topic_id AND topics.category_id = categories.id
      WHERE indexes.index_topic_id > 0
        AND topics.deleted_at IS NULL
        AND topics.archetype <> 'private_message'
        AND NOT EXISTS (SELECT 1 FROM shared_drafts WHERE topic_id = topics.id)
        AND NOT EXISTS (
          SELECT 1 FROM category_custom_fields
          WHERE category_id = categories.id AND name = 'doc_categories_documentation'
        )
      ORDER BY categories.id
      FOR UPDATE OF categories
    SQL
    return if category_ids.empty?

    DB.exec(<<~SQL, category_ids:)
      INSERT INTO category_custom_fields (category_id, name, value, created_at, updated_at)
      SELECT id, 'doc_categories_documentation', 't', CURRENT_TIMESTAMP, CURRENT_TIMESTAMP
      FROM categories
      WHERE id IN (:category_ids)
        AND NOT EXISTS (
          SELECT 1 FROM category_custom_fields
          WHERE category_id = categories.id AND name = 'doc_categories_documentation'
        )
    SQL
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
