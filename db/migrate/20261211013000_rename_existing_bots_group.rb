# frozen_string_literal: true

class RenameExistingBotsGroup < ActiveRecord::Migration[8.0]
  # Free the name `bots` for the new automatic group (id 6), created by seeds.
  def up
    group_id, old_name = DB.query_array(<<~SQL).first
      SELECT id, name FROM groups WHERE lower(name) = 'bots' AND id <> 6
    SQL

    if group_id
      new_name = free_name("bots_legacy_#{group_id}")
      DB.exec("UPDATE groups SET name = :new_name WHERE id = :group_id", new_name:, group_id:)

      Migration::GroupMentionSlugRewriter.update_posts!(
        old_slug: old_name,
        new_slug: new_name,
        group_id:,
      )
    end

    # Groups and users share a namespace, so a user called `bots` would fail
    # the group's creation (and with it, seeding and bot creation).
    user_id = DB.query_single("SELECT id FROM users WHERE username_lower = 'bots'").first
    return if user_id.nil?

    new_username = free_name("bots_#{user_id.abs}")
    DB.exec(<<~SQL, user_id:, new_username:)
      UPDATE users SET username = :new_username, username_lower = lower(:new_username)
      WHERE id = :user_id
    SQL
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end

  private

  def free_name(name)
    taken = DB.query_single(<<~SQL, name:).any?
      SELECT 1 FROM groups WHERE lower(name) = lower(:name)
      UNION ALL
      SELECT 1 FROM users WHERE username_lower = lower(:name)
    SQL

    taken ? "#{name}_#{SecureRandom.hex(3)}" : name
  end
end
