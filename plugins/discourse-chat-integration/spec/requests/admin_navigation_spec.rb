# frozen_string_literal: true

RSpec.describe "Chat integrations in the new admin navigation" do
  it "puts the providers' settings on Providers, whose pages edit them, and the integration's own on Settings" do
    providers = SiteSetting.admin_tab_settings["chat-integrations/providers"]
    settings = SiteSetting.admin_tab_settings["chat-integrations/settings"]

    expect(providers["form"]).to include(
      "chat_integration_slack_enabled",
      "chat_integration_telegram_access_token",
    )
    # The feature's switch edits the first one, so the tab lists the others.
    expect(settings["common"]).to contain_exactly(
      "chat_integration_enabled",
      "chat_integration_discourse_username",
      "chat_integration_delay_seconds",
    )
  end
end
