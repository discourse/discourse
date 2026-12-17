# frozen_string_literal: true

class CreateAccessControlListPropagations < ActiveRecord::Migration[8.1]
  def change
    create_table :access_control_list_propagations do |t|
      # Bulk ACL replacement and cleanup can delete ACLs without model callbacks.
      t.references :access_control_list,
                   null: false,
                   index: false,
                   foreign_key: {
                     on_delete: :cascade,
                   }
      t.string :grantee_type, limit: 5, null: false
      t.bigint :grantee_id, null: false
      t.timestamps

      t.check_constraint "grantee_type IN ('group', 'user')",
                         name: "access_control_list_propagations_grantee_type_check"
      t.index %i[access_control_list_id grantee_type grantee_id],
              unique: true,
              name: "idx_acl_propagations_by_grant"
      t.index %i[grantee_type grantee_id], name: "idx_acl_propagations_by_grantee"
    end

    up_only { execute <<~SQL }
        INSERT INTO access_control_list_propagations
          (access_control_list_id, grantee_type, grantee_id, created_at, updated_at)
        SELECT acl.id, grantee.type, grantee.id, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP
        FROM access_control_policies AS policy
        JOIN access_control_lists AS acl USING (target_type, target_id)
        CROSS JOIN LATERAL (
          SELECT 'user' AS type, unnest(acl.allowed_user_ids) AS id
          UNION ALL
          SELECT 'group', unnest(acl.allowed_group_ids)
        ) AS grantee
        WHERE policy.apply_to_children AND acl.permission <> 'owner'
        ON CONFLICT (access_control_list_id, grantee_type, grantee_id) DO NOTHING
      SQL
  end
end
