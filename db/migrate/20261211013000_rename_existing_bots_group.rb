# frozen_string_literal: true

class RenameExistingBotsGroup < ActiveRecord::Migration[8.0]
  def up
    # Free the name for the new `bots` automatic group (id 6), created by seeds.
    group_id, old_name = DB.query_array(<<~SQL).first
      SELECT id, name FROM groups WHERE lower(name) = 'bots' AND id <> 6
    SQL

    return if group_id.blank?

    new_name = "bots_legacy_#{group_id}"
    new_name += "_#{SecureRandom.hex(4)}" if DB.query_single(<<~SQL, name: new_name).any?
      SELECT 1 FROM groups WHERE lower(name) = lower(:name)
      UNION ALL
      SELECT 1 FROM users WHERE username_lower = lower(:name)
    SQL
    DB.exec("UPDATE groups SET name = :new_name WHERE id = :group_id", new_name:, group_id:)

    Migration::GroupMentionSlugRewriter.update_posts!(
      old_slug: old_name,
      new_slug: new_name,
      group_id:,
    )
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
