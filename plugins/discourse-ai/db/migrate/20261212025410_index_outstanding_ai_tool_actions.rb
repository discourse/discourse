# frozen_string_literal: true

class IndexOutstandingAiToolActions < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  INDEX_NAME = "idx_reviewables_on_outstanding_ai_tool_actions"

  def up
    payload = %q{replace(reviewables.payload::text, '\u0000', '\ufffd')::json}
    execution_status = "#{payload} -> 'tool_execution' ->> 'status'"
    follow_up = <<~SQL
      #{execution_status} IN ('succeeded', 'failed')
      AND #{payload} ->> 'continuation_started_at' IS NULL
      AND #{payload} ->> 'continuation_failed_at' IS NULL
      AND #{payload} -> 'tool_execution' ->> 'continuation_skipped_at' IS NULL
      AND (#{payload} ->> 'continuation' IS NOT NULL OR #{payload} ->> 'chat_message_id' IS NOT NULL)
    SQL
    predicate = <<~SQL
      reviewables.type = 'ReviewableAiToolAction' AND reviewables.status = 1
      AND (#{execution_status} IN ('pending', 'running') OR (#{follow_up}))
    SQL

    remove_index :reviewables, name: INDEX_NAME, algorithm: :concurrently, if_exists: true
    add_index :reviewables, :id, name: INDEX_NAME, where: predicate, algorithm: :concurrently
  end

  def down
    remove_index :reviewables, name: INDEX_NAME, algorithm: :concurrently, if_exists: true
  end
end
