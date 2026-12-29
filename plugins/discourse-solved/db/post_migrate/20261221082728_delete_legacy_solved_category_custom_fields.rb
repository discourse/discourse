# frozen_string_literal: true

class DeleteLegacySolvedCategoryCustomFields < ActiveRecord::Migration[8.1]
  def up
    # Runs after BackfillSolvedCategorySettingsFromCustomFields has copied any
    # writes made by old processes during the deploy.
    execute <<~SQL
      DELETE FROM category_custom_fields
      WHERE name IN (
        'enable_accepted_answers',
        'notify_on_staff_accept_solved',
        'empty_box_on_unsolved',
        'enable_shared_issues',
        'solved_topics_auto_close_hours'
      )
    SQL
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
