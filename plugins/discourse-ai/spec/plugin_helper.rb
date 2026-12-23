# frozen_string_literal: true

module DiscourseAi::ChatBotHelper
  def toggle_enabled_bots(bots: [])
    SiteSetting.ai_bot_enabled = true if bots.any?
    SiteSetting.ai_bot_enabled_llms = bots.map(&:id).join("|")
    DiscourseAi::AiBot::SiteSettingsExtension.enable_or_disable_ai_bots
  end

  def assign_fake_provider_to(setting_name)
    Fabricate(:fake_model).tap do |fake_llm|
      SiteSetting.public_send("#{setting_name}=", "#{fake_llm.id}")
    end
  end

  def assign_agent_to(setting_name, allowed_group_ids)
    Fabricate(:ai_agent, allowed_group_ids: allowed_group_ids).tap do |p|
      SiteSetting.public_send("#{setting_name}=", p.id)
    end
  end
end

RSpec.shared_context "with AI bot enabled" do
  # Provision the built-in agents' users once, inside the group's transaction.
  # Per-example activation still provisions any agents created by the example's fixtures.
  if respond_to?(:before_all)
    before_all do
      SiteSetting.discourse_ai_enabled = true
      SiteSetting.ai_bot_enabled = true
    end
  end

  before do
    SiteSetting.discourse_ai_enabled = true
    SiteSetting.ai_bot_enabled = true
  end
end

RSpec.configure do |config|
  config.include DiscourseAi::ChatBotHelper
  config.before { AiAgent.agent_cache.flush! }
end
