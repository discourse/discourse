# frozen_string_literal: true

class IndexFailedAiCompletions < ActiveRecord::Migration[8.0]
  disable_ddl_transaction!

  INDEX_NAME = "idx_ai_api_audit_logs_failed_id"
  HTTP_FAILURE =
    "(response_status IS NOT NULL AND response_status NOT BETWEEN 200 AND 299) OR " \
      "(response_status IS NULL AND COALESCE(response_tokens, 0) <= 0)"

  def up
    replace_index("completion_state = 4 OR #{HTTP_FAILURE}")
  end

  def down
    replace_index(HTTP_FAILURE)
  end

  private

  def replace_index(condition)
    remove_index :ai_api_audit_logs, name: INDEX_NAME, algorithm: :concurrently, if_exists: true
    add_index :ai_api_audit_logs, :id, name: INDEX_NAME, where: condition, algorithm: :concurrently
  end
end
