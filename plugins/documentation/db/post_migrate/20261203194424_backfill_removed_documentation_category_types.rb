# frozen_string_literal: true

class BackfillRemovedDocumentationCategoryTypes < ActiveRecord::Migration[8.1]
  def up
    # Lock removed categories before checking their fields, since an admin can re-enable the type during deployment.
    category_ids = DB.query_single(<<~SQL)
      SELECT categories.id
      FROM categories
      JOIN (
        SELECT DISTINCT ON (category_id) category_id, custom_type
        FROM user_histories
        WHERE category_id IS NOT NULL
          AND custom_type IN ('configure_category_type', 'unconfigure_category_type')
          AND details = 'category_type: documentation'
        ORDER BY category_id, id DESC
      ) latest_change ON latest_change.category_id = categories.id
      WHERE latest_change.custom_type = 'unconfigure_category_type'
      ORDER BY categories.id
      FOR UPDATE OF categories
    SQL
    return if category_ids.empty?

    DB.exec(<<~SQL, category_ids:)
      INSERT INTO category_custom_fields (category_id, name, value, created_at, updated_at)
      SELECT id, 'doc_categories_documentation', 'f', CURRENT_TIMESTAMP, CURRENT_TIMESTAMP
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
