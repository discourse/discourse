# frozen_string_literal: true

class MarkExternalBotStartedAiConversations < ActiveRecord::Migration[8.1]
  LOGGED_IN_USERS_GROUP_ID = 5
  EVERYONE_GROUP_ID = 0
  DEFAULT_AI_BOT_ALLOWED_GROUPS = "3|14"

  def up
    if DB.query_single("SELECT 1 FROM ai_agents WHERE external_bot AND enabled LIMIT 1").empty?
      return
    end

    bot_group_ids =
      (
        DB.query_single(
          "SELECT value FROM site_settings WHERE name = 'ai_bot_allowed_groups'",
        ).first || DEFAULT_AI_BOT_ALLOWED_GROUPS
      ).split("|").map(&:to_i)
    return if bot_group_ids.empty?

    # Mirrors the topic_created rule: no group recipients, and every human
    # recipient can use both the AI bot and this agent.
    DB.exec(
      <<~SQL,
        WITH conversations AS (
          SELECT t.id AS topic_id, a.id AS agent_id
          FROM ai_agents a
          JOIN topics t ON t.user_id = a.user_id
          WHERE a.external_bot
            AND a.enabled
            AND t.archetype = 'private_message'
            AND t.deleted_at IS NULL
            AND t.created_at >= a.created_at
            AND NOT EXISTS (SELECT 1 FROM topic_allowed_groups tag WHERE tag.topic_id = t.id)
            AND EXISTS (
              SELECT 1 FROM topic_allowed_users tau WHERE tau.topic_id = t.id AND tau.user_id > 0
            )
            AND NOT EXISTS (
              SELECT 1
              FROM topic_allowed_users tau
              WHERE tau.topic_id = t.id
                AND tau.user_id > 0
                AND NOT (
                  (
                    :logged_in IN (:bot_group_ids)
                    OR EXISTS (
                      SELECT 1 FROM group_users gu
                      WHERE gu.user_id = tau.user_id AND gu.group_id IN (:bot_group_ids)
                    )
                  )
                  AND (
                    a.allowed_group_ids && ARRAY[:everyone, :logged_in]
                    OR EXISTS (
                      SELECT 1 FROM group_users gu
                      WHERE gu.user_id = tau.user_id AND gu.group_id = ANY(a.allowed_group_ids)
                    )
                  )
                )
            )
            AND NOT EXISTS (
              SELECT 1 FROM topic_custom_fields tcf
              WHERE tcf.topic_id = t.id AND tcf.name = 'is_ai_bot_pm'
            )
        ),
        agent_ids AS (
          INSERT INTO topic_custom_fields (topic_id, name, value, created_at, updated_at)
          SELECT c.topic_id, 'ai_agent_id', c.agent_id::text, NOW(), NOW()
          FROM conversations c
          WHERE NOT EXISTS (
            SELECT 1 FROM topic_custom_fields tcf
            WHERE tcf.topic_id = c.topic_id AND tcf.name = 'ai_agent_id'
          )
        )
        INSERT INTO topic_custom_fields (topic_id, name, value, created_at, updated_at)
        SELECT topic_id, 'is_ai_bot_pm', 't', NOW(), NOW()
        FROM conversations
      SQL
      bot_group_ids:,
      logged_in: LOGGED_IN_USERS_GROUP_ID,
      everyone: EVERYONE_GROUP_ID,
    )
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
