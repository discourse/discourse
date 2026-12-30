# frozen_string_literal: true

if defined?(FastFabricator)
  FastFabricator.register_guard(:user) { SiteSetting.disable_discourse_narrative_bot_welcome_post }
end
