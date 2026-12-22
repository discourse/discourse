# frozen_string_literal: true
class AddAllowedIpsIncludeDefaultToApiKeys < ActiveRecord::Migration[8.1]
  def up
    add_column :api_keys, :allowed_ips_include_default, :boolean, null: false, default: true

    # Lists set before this column existed meant "only these addresses".
    execute <<~SQL
      UPDATE api_keys
      SET allowed_ips_include_default = false
      WHERE cardinality(allowed_ips) > 0
    SQL
  end

  def down
    remove_column :api_keys, :allowed_ips_include_default
  end
end
