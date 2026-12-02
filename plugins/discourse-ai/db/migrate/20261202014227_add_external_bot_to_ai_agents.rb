# frozen_string_literal: true

class AddExternalBotToAiAgents < ActiveRecord::Migration[8.0]
  def change
    add_column :ai_agents, :external_bot, :boolean, null: false, default: false
    add_column :ai_agents, :title_llm_model_id, :bigint
    add_index :ai_agents, :user_id, unique: true, where: "external_bot"
  end
end
