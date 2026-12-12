# frozen_string_literal: true

RSpec.describe DiscourseAi::Agents::Tools::UpdateThemeSetting do
  fab!(:user, :admin)
  fab!(:theme)
  fab!(:topic) { Fabricate(:private_message_topic, user:, recipient: Discourse.system_user) }

  it "rejects a credential-like theme setting before approval" do
    context = DiscourseAi::Agents::BotContext.new(topic:, user:, guardian: user.guardian)
    tool =
      described_class.new(
        {
          theme_id: theme.id,
          name: "service_api_key",
          operation: "set",
          value: "synthetic-credential",
        },
        bot_user: Discourse.system_user,
        llm: nil,
        context:,
      )

    expect(tool.validation_error).to eq(status: "error", error: I18n.t("invalid_access"))
  end
end
