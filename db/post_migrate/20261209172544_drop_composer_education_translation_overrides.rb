# frozen_string_literal: true
class DropComposerEducationTranslationOverrides < ActiveRecord::Migration[8.0]
  def up
    execute <<~SQL
      DELETE FROM translation_overrides
      WHERE translation_key IN ('education.new-topic', 'education.new-reply', 'education.until_posts')
    SQL
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
