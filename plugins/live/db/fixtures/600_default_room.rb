# frozen_string_literal: true

if !Rails.env.test? && SiteSetting.live_enabled?
  Live::DefaultRoomSeeder.ensure!
  Live::AgentBot.ensure!
end
