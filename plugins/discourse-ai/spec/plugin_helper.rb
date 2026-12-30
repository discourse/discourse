# frozen_string_literal: true

module DiscourseAi::ChatBotHelper
  def toggle_enabled_bots(bots: [])
    SiteSetting.ai_bot_enabled = true if bots.any?
    SiteSetting.ai_bot_enabled_llms = bots.map(&:id).join("|")
  end

  def prepare_ai_bot_fixtures(bots:)
    SiteSetting.provider.save(:discourse_ai_enabled, "t", SiteSetting.types[:bool])
    SiteSetting.provider.save(:ai_bot_enabled, "t", SiteSetting.types[:bool])
    SiteSetting.provider.save(
      :ai_bot_enabled_llms,
      bots.map(&:id).join("|"),
      SiteSetting.types[:list],
    )
    SiteSetting.refresh!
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

  # a PM with only the system bot, which agent tools count as a private conversation
  def private_conversation_context(user)
    topic = Fabricate(:private_message_topic, user:, recipient: Discourse.system_user)
    DiscourseAi::Agents::BotContext.new(user:, topic:, messages: [])
  end

  def enable_legacy_discover
    SiteSetting.provider.save(:ai_discover_enabled, "t", SiteSetting.types[:bool])
    SiteSetting.refresh!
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
