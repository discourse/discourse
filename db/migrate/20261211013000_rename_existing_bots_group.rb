# frozen_string_literal: true

class RenameExistingBotsGroup < ActiveRecord::Migration[8.0]
  def up
    # Free the name for the new `bots` automatic group (id 6), created by seeds.
    group_id = DB.query_single(<<~SQL).first
      UPDATE groups SET name = 'bots_legacy_' || id::text
      WHERE lower(name) = 'bots' AND id <> 6
      RETURNING id
    SQL

    return if group_id.blank?

    Migration::GroupMentionSlugRewriter.update_posts!(
      old_slug: "bots",
      new_slug: "bots_legacy_#{group_id}",
      group_id:,
    )
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
