# frozen_string_literal: true

class AddUserIdsToAutomationFields < ActiveRecord::Migration[8.1]
  SELECTOR_FIELDS = {
    "post" => {
      "name" => "creator",
      "value" => "updated_user",
    },
    "topic" => {
      "name" => "creator",
      "value" => "updated_user",
    },
  }
  BATCH_SIZE = 500

  def up
    rows = DB.query(<<~SQL)
        SELECT f.id, f.component, f.name, f.target, f.metadata,
               f.automation_id, a.script
        FROM discourse_automation_fields f
        INNER JOIN discourse_automation_automations a ON a.id = f.automation_id
        WHERE f.component IN ('user', 'users', 'email_group_user')
          AND f.metadata IS NOT NULL
          AND f.metadata ? 'value'
          AND NOT (f.metadata ? 'user_ids')
          AND NOT (f.metadata ? 'unresolved')
      SQL

    return if rows.empty?

    rows = rows.to_a
    group_names = []
    usernames = []

    rows.each do |row|
      value = metadata_hash(row.metadata)["value"]
      next if value.blank?

      if value.is_a?(Array)
        value.each do |entry|
          next if entry.blank? || entry.to_s.include?("@")

          group_names << entry.to_s if row.component == "email_group_user"
          usernames << normalize_username(entry)
        end
      elsif !selector_value?(row, value.to_s)
        usernames << normalize_username(value)
      end
    end

    existing_groups = load_groups(group_names.uniq)
    users_by_username = load_users(usernames.compact.uniq)
    stale_automation_ids = []

    rows.each do |row|
      metadata = metadata_hash(row.metadata)
      value = metadata["value"]
      next if value.blank?

      if value.is_a?(Array)
        kept_values = []
        user_ids = []
        unresolved = []

        value.each do |entry|
          if entry.blank? || entry.to_s.include?("@")
            kept_values << entry
            user_ids << 0
          elsif row.component == "email_group_user" && existing_groups.include?(entry.to_s)
            kept_values << entry
            user_ids << 0
          elsif (user = users_by_username[normalize_username(entry)])
            kept_values << user[:username]
            user_ids << user[:id]
          else
            unresolved << entry.to_s
          end
        end

        metadata["value"] = kept_values
        metadata["user_ids"] = user_ids
        metadata["unresolved"] = unresolved if unresolved.present?
        stale_automation_ids << row.automation_id if unresolved.present? && kept_values.empty?
      elsif selector_value?(row, value.to_s)
        metadata["user_ids"] = [0]
      elsif (user = users_by_username[normalize_username(value)])
        metadata["value"] = user[:username]
        metadata["user_ids"] = [user[:id]]
      else
        stale_automation_ids << row.automation_id
        metadata = metadata.except("value").merge("unresolved" => value.to_s)
      end

      DB.exec(<<~SQL, id: row.id, metadata: metadata.to_json)
          UPDATE discourse_automation_fields
          SET metadata = :metadata::jsonb
          WHERE id = :id
        SQL
    end

    stale_automation_ids
      .uniq
      .each_slice(BATCH_SIZE) do |automation_ids|
        DB.exec(<<~SQL, automation_ids: "{#{automation_ids.join(",")}}")
        UPDATE discourse_automation_automations
        SET enabled = FALSE
        WHERE id = ANY(:automation_ids::bigint[])
      SQL
      end
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end

  private

  def metadata_hash(metadata)
    if metadata.is_a?(String)
      JSON.parse(metadata)
    else
      metadata.to_h.deep_stringify_keys
    end
  end

  def selector_value?(row, value)
    selector = SELECTOR_FIELDS[row.script]
    selector.present? && row.component == "user" && row.name == selector["name"] &&
      value == selector["value"]
  end

  def load_groups(group_names)
    names = []

    group_names.each_slice(BATCH_SIZE) do |batch|
      params = batch.each_with_index.to_h { |name, index| [:"g#{index}", name] }
      placeholders = batch.each_index.map { |index| ":g#{index}" }.join(", ")

      DB.query(<<~SQL, params).each { |row| names << row.name }
          SELECT name
          FROM groups
          WHERE name IN (#{placeholders})
        SQL
    end

    names
  end

  def load_users(normalized_usernames)
    users = {}

    normalized_usernames.each_slice(BATCH_SIZE) do |batch|
      params = batch.each_with_index.to_h { |name, index| [:"u#{index}", name] }
      placeholders = batch.each_index.map { |index| ":u#{index}" }.join(", ")

      DB
        .query(<<~SQL, params)
          SELECT id, username, username_lower
          FROM users
          WHERE username_lower IN (#{placeholders})
        SQL
        .each { |row| users[row.username_lower] = { id: row.id.to_i, username: row.username } }
    end

    users
  end

  def normalize_username(username)
    username.to_s.unicode_normalize.downcase if username.present?
  end
end
