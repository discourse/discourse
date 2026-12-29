# frozen_string_literal: true

class EnableAllModalitiesForExternalBotAgents < ActiveRecord::Migration[8.1]
  def up
    execute <<~SQL
      UPDATE ai_agents
      SET allow_personal_messages = true,
          allow_topic_mentions = true,
          allow_chat_direct_messages = true,
          allow_chat_channel_mentions = true
      WHERE external_bot
    SQL
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
