# frozen_string_literal: true

RSpec.describe "Narrative bot admin settings" do
  fab!(:admin)

  before { sign_in(admin) }

  # parity: plugin-narrative-bot.settings.setting-set
  it "lists the bot's visible settings" do
    get "/admin/config/site_settings.json", params: { plugin: "discourse-narrative-bot" }

    expect(response.status).to eq(200)
    expect(response.parsed_body["site_settings"].map { it["setting"] }).to contain_exactly(
      "discourse_narrative_bot_enabled",
      "disable_discourse_narrative_bot_welcome_post",
      "discourse_narrative_bot_welcome_post_type",
      "discourse_narrative_bot_welcome_post_delay",
      "discourse_narrative_bot_ignored_usernames",
      "discourse_narrative_bot_disable_public_replies",
    )
    expect(response.parsed_body["site_settings"].map { it["admin_level"] }.uniq).to eq(["legacy"])

    get "/admin/plugins/discourse-narrative-bot/settings"
    expect(response).to redirect_to("/admin/all-settings?filter=plugin%3Adiscourse-narrative-bot")
  end
end
