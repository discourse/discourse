# frozen_string_literal: true

class AddAggregateIndexesToMcpOauthAccessTokens < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  USABLE_INDEX = "idx_mcp_access_tokens_on_authorization_and_expiry"
  LAST_USED_INDEX = "idx_mcp_access_tokens_on_authorization_and_last_used"

  def up
    remove_index :mcp_oauth_access_tokens,
                 name: USABLE_INDEX,
                 algorithm: :concurrently,
                 if_exists: true
    remove_index :mcp_oauth_access_tokens,
                 name: LAST_USED_INDEX,
                 algorithm: :concurrently,
                 if_exists: true

    add_index :mcp_oauth_access_tokens,
              %i[mcp_oauth_authorization_id revoked_at expires_at],
              name: USABLE_INDEX,
              algorithm: :concurrently

    add_index :mcp_oauth_access_tokens,
              %i[mcp_oauth_authorization_id last_used_at],
              name: LAST_USED_INDEX,
              algorithm: :concurrently
  end

  def down
    remove_index :mcp_oauth_access_tokens,
                 name: USABLE_INDEX,
                 algorithm: :concurrently,
                 if_exists: true
    remove_index :mcp_oauth_access_tokens,
                 name: LAST_USED_INDEX,
                 algorithm: :concurrently,
                 if_exists: true
  end
end
