# frozen_string_literal: true

class AddAssessmentFieldsToAiReviewableSuggestions < ActiveRecord::Migration[8.1]
  def change
    add_column :ai_reviewable_suggestions, :evaluation_mode, :string, default: "action", null: false
    add_column :ai_reviewable_suggestions, :spam_probability, :float
    add_column :ai_reviewable_suggestions, :other_concern_probability, :float
    add_column :ai_reviewable_suggestions, :negative_action_name, :string
    add_column :ai_reviewable_suggestions, :outcome_detail, :string
    add_column :ai_reviewable_suggestions,
               :custom_instructions_used,
               :boolean,
               default: false,
               null: false
    add_column :ai_reviewable_suggestions, :reviewable_version, :integer
  end
end
