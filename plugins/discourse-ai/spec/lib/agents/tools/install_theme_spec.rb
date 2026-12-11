# frozen_string_literal: true

RSpec.describe DiscourseAi::Agents::Tools::InstallTheme do
  fab!(:admin)
  fab!(:theme)
  fab!(:private_topic) do
    Fabricate(:private_message_topic, user: admin, recipient: Discourse.system_user)
  end

  it "reports skipped components without revealing their URLs or import errors" do
    theme.skipped_child_components = [
      { url: "https://example.com/component?token=fixture-token", error: "fixture-token" },
    ]
    RemoteTheme.stubs(:import_theme).returns(theme)
    tool =
      described_class.new(
        {
          remote_url: "https://example.com/theme.git",
          confirm_external_code: true,
          confirm_run_migrations: true,
        },
        bot_user: Discourse.system_user,
        llm: nil,
        context: DiscourseAi::Agents::BotContext.new(user: admin, topic: private_topic),
      )

    expect(tool.invoke).to match(theme: a_hash_including(id: theme.id), skipped_component_count: 1)
  end
end
