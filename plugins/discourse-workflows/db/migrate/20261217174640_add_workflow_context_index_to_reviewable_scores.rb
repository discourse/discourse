# frozen_string_literal: true

class AddWorkflowContextIndexToReviewableScores < ActiveRecord::Migration[8.0]
  disable_ddl_transaction!

  INDEX_NAME = "idx_reviewable_scores_on_workflow_context"

  def up
    remove_index :reviewable_scores, name: INDEX_NAME, algorithm: :concurrently, if_exists: true
    add_index :reviewable_scores,
              %i[context reviewable_id],
              name: INDEX_NAME,
              where: "starts_with(context, 'discourse_workflows:workflow:')",
              algorithm: :concurrently
  end

  def down
    remove_index :reviewable_scores, name: INDEX_NAME, algorithm: :concurrently
  end
end
