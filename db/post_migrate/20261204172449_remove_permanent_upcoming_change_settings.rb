# frozen_string_literal: true

class RemovePermanentUpcomingChangeSettings < ActiveRecord::Migration[8.1]
  SETTINGS = %w[
    enable_simplified_category_creation
    enable_support_category_type_setup
    enable_new_defaults_for_trust_level_3_requirements
    reporting_improvements
    enable_new_post_reply_count_position
    enable_ai_bot_starred_conversations
    enable_events_category_type_setup
    enable_ideas_category_type_setup
    enable_discourse_reactions_by_default
    enable_new_checkbox_style
    floating_dismiss_topics_on_mobile
  ]

  def up
    quoted = SETTINGS.map { |name| "'#{name}'" }.join(", ")

    execute(<<~SQL)
      DELETE FROM site_settings WHERE name IN (#{quoted})
    SQL

    execute(<<~SQL)
      DELETE FROM site_setting_groups WHERE name IN (#{quoted})
    SQL
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
