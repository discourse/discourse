# frozen_string_literal: true

require "rotp"

RSpec.describe "Connect an external AI bot" do
  fab!(:admin) { Fabricate(:admin, refresh_auto_groups: true) }

  let(:editor) { PageObjects::Pages::AdminExternalAiAgent.new }

  before do
    enable_current_plugin
    SiteSetting.ai_bot_enabled = false
    SiteSetting.ai_bot_add_to_community_section = true
    SiteSetting.ai_bot_add_to_header = true
    SiteSetting.navigation_menu = "sidebar"
    SiteSetting.ai_bot_allowed_groups = Group::AUTO_GROUPS[:staff].to_s
    sign_in(admin)
  end

  it "lets the admin keep unfinished two-factor verification when disconnecting" do
    factor = Fabricate(:user_second_factor_totp, user: admin)
    bot = Fabricate(:bot, interactive_bot: true)
    agent = Fabricate(:ai_agent, external_bot: true, user: bot)
    editor.visit_agent(agent)
    editor.open_admin_grant.submit
    expect(page).to have_current_path(%r{/session/2fa\?nonce=})
    verification_url = page.current_url

    editor.visit_agent(agent)
    editor.open_disconnect
    expect(page).to have_content(
      I18n.t("js.discourse_ai.ai_agent.external.cancel_unfinished_admin_verification"),
    )
    expect(editor.disconnect_form.field("cancel_pending_admin")).to be_checked
    editor.disconnect_form.field("cancel_pending_admin").uncheck
    editor.disconnect_form.submit
    expect(page).to have_current_path(PageObjects::Pages::AdminExternalAiAgent::AGENTS_PATH)

    visit verification_url
    PageObjects::Pages::SecondFactorAuth.new.verify_totp(ROTP::TOTP.new(factor.data).now)
    expect(page).to have_current_path("/admin/users/#{bot.id}/#{bot.username}")
    expect(bot.reload).to be_admin
  end

  it "verifies two-factor authentication before showing a new key for a connected admin bot" do
    factor = Fabricate(:user_second_factor_totp, user: admin)
    bot = Fabricate(:bot, interactive_bot: true)
    agent = Fabricate(:ai_agent, external_bot: true, user: bot)
    bot.grant_admin!
    bot.bot_role_grants.create!(role: :admin, timeframe: "forever", granted_by: admin)
    editor.visit_agent(agent)
    editor.generate_key

    expect(page).to have_content(
      I18n.t("second_factor_auth.actions.create_api_key.single_user", username: bot.username),
    )
    expect(bot.api_keys).to be_empty
    PageObjects::Pages::SecondFactorAuth.new.verify_totp(ROTP::TOTP.new(factor.data).now)

    expect(page).to have_current_path(
      "#{PageObjects::Pages::AdminExternalAiAgent::AGENTS_PATH}/#{agent.id}/external",
    )
    expect(ApiKey.with_key(editor.generated_key).sole.user).to eq(bot)
    page.refresh
    expect(editor).to have_no_generated_key
  end

  it "generates a key for an existing connection, forgets it on reload, and revokes it on disconnect" do
    bot = Fabricate(:bot, interactive_bot: true)
    agent = Fabricate(:ai_agent, external_bot: true, user: bot)
    editor.visit_agent(agent)
    expect(editor).to have_setup_text("No API key")
    editor.generate_key
    expect(editor.generated_key).to match(/\A\w{32,}\z/)
    expect(editor).to have_setup_text("1 API key")

    page.refresh
    expect(editor).to have_instructions_step
    expect(editor).to have_no_generated_key
    editor.open_disconnect
    editor.disconnect_form.field("revoke_api_keys").check
    editor.disconnect_form.submit

    expect(page).to have_current_path(PageObjects::Pages::AdminExternalAiAgent::AGENTS_PATH)
    expect(editor).to have_no_agent_row(agent)
    visit "/admin/api/keys?username=#{bot.username}"
    expect(page).to have_css(".status-label.--inactive", text: "Revoked")
  end
end
