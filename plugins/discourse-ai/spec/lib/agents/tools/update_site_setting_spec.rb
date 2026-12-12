# frozen_string_literal: true

RSpec.describe DiscourseAi::Agents::Tools::UpdateSiteSetting do
  fab!(:admin)
  fab!(:topic) { Fabricate(:private_message_topic, user: admin, recipient: Discourse.system_user) }

  it "honors the Agent setting veto when preparing and applying a reset" do
    SiteSetting.min_post_length = 42
    bot = Discourse.system_user
    tool =
      described_class.new(
        { setting: "min_post_length", operation: "reset_to_default", expected_current_value: 42 },
        bot_user: bot,
        llm: nil,
        context: DiscourseAi::Agents::BotContext.new(user: admin, topic: topic),
      )
    plugin = Plugin::Instance.new
    value = SiteSetting.defaults[:min_post_length].to_s
    veto =
      proc do |error, setting, proposed_value, guardian|
        if setting == :min_post_length && proposed_value == value && guardian.user == admin
          "This setting cannot be reset."
        else
          error
        end
      end

    expect(tool.validation_error).to be_nil
    plugin.register_modifier(:ai_bot_site_setting_change_error, &veto)
    expected = { status: "error", error: "This setting cannot be reset." }
    expect(tool.validation_error).to eq(expected)
    expect(tool.invoke).to eq(expected)
    expect(SiteSetting.min_post_length).to eq(42)
  ensure
    if plugin && veto
      DiscoursePluginRegistry.unregister_modifier(plugin, :ai_bot_site_setting_change_error, &veto)
    end
  end
end
