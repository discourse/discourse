# frozen_string_literal: true

class AddDecisionScoresToAiReviewableSuggestions < ActiveRecord::Migration[8.1]
  def change
    add_column :ai_reviewable_suggestions, :action_probabilities, :jsonb
    add_column :ai_reviewable_suggestions, :issue_probability, :float

    up_only { execute <<~SQL }
        INSERT INTO site_settings (name, value, data_type, created_at, updated_at)
        SELECT 'ai_reviewable_detection_min_confidence', value, data_type, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP
        FROM site_settings
        WHERE name = 'ai_reviewable_action_min_confidence'
        ON CONFLICT (name) DO NOTHING
      SQL
  end
end
