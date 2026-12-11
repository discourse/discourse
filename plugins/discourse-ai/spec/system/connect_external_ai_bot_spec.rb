# frozen_string_literal: true

require "rotp"

RSpec.describe "Connect an external AI bot" do
  fab!(:admin) { Fabricate(:admin, refresh_auto_groups: true) }

  let(:cdp) { PageObjects::CDP.new }
  let(:editor) { PageObjects::Pages::AdminExternalAiAgent.new }
  let(:conversations) { PageObjects::Components::AiPmHomepage.new }
  let(:topic_page) { PageObjects::Pages::Topic.new }
  let(:i18n_prefix) { "js.discourse_ai.ai_agent.external" }

  before do
    enable_current_plugin
    SiteSetting.ai_bot_enabled = false
    SiteSetting.ai_bot_add_to_community_section = true
    SiteSetting.ai_bot_add_to_header = true
    SiteSetting.navigation_menu = "sidebar"
    SiteSetting.ai_bot_allowed_groups = Group::AUTO_GROUPS[:staff].to_s
    sign_in(admin)
  end

  it "connects an external bot and gets its reply without a language model" do
    editor.visit_connect
    form = editor.connect_form
    expect(form.field("bot_source")).to have_value("new")
    expect(form.field("bot_trust_level")).to have_value("2")
    expect(form.field("generate_api_key")).to be_checked
    form.field("name").fill_in("Onboarding helper")
    expect(editor).to have_suggested_username("Onboarding_helper")
    form.field("description").fill_in("Answers questions about getting started")
    form.submit

    expect(editor).to have_instructions_step
    key = editor.generated_key
    expect(key).to match(/\A\w{32,}\z/)
    cdp.allow_clipboard
    editor.copy_instructions
    instructions = cdp.read_clipboard
    api_key_line =
      I18n.t("#{i18n_prefix}.instructions.text").lines.find { |line| line.include?("Api-Key:") }
    expect(instructions).to include(api_key_line.strip)
    expect(instructions).not_to include(key)
    expect(editor).to have_setup_text(I18n.t("#{i18n_prefix}.instructions.copied"))
    editor.copy_key
    expect(cdp.read_clipboard).to eq(key)

    agent = AiAgent.find_by!(name: "Onboarding helper")
    expect(editor).to have_setup_text(I18n.t("#{i18n_prefix}.notice.title"))
    editor.enable_feature
    expect(editor).to have_setup_text(I18n.t("#{i18n_prefix}.setup.feature_on"))

    editor.talk
    expect(page).to have_current_path("/discourse-ai/ai-bot/conversations?agent=onboarding-helper")
    expect(conversations.agent_selector).to have_selected_name("Onboarding helper")
    question = "Can you help me get started with this forum?"
    conversations.input.fill_in(with: question)
    conversations.submit
    expect(topic_page).to have_post_content(post_number: 1, content: question)

    topic = Post.find_by!(raw: question).topic
    reply = "Yes, take a look at the community guidelines first."
    PostCreator.create!(agent.user, topic_id: topic.id, raw: reply)
    expect(topic_page).to have_post_content(post_number: 2, content: reply)

    editor.visit_agent(agent)
    expect(editor).to have_setup_text(I18n.t("#{i18n_prefix}.setup.posted"))
    expect(editor).to have_setup_text(I18n.t("#{i18n_prefix}.instructions.copied"))
    visit "/latest"
    expect(PageObjects::Components::AiBotNavigation.new).to have_shortcuts
  end

  it "returns to the editor after 2FA and offers to revoke the role on disconnect" do
    factor = Fabricate(:user_second_factor_totp, user: admin)
    bot = Fabricate(:bot, interactive_bot: true)
    agent = Fabricate(:ai_agent, external_bot: true, user: bot)
    editor.visit_agent(agent)
    editor.generate_key
    key = editor.generated_key

    form = editor.open_admin_grant
    expect(form).to have_an_alert(I18n.t("admin_js.admin.bot_roles.copy_key_warning"))
    form.submit
    expect(editor.generated_key).to eq(key)
    form.field("key_saved").check
    form.submit

    PageObjects::Pages::AdminBotRoles.new.verify_totp(ROTP::TOTP.new(factor.data).now)
    expect(page).to have_current_path(
      "#{PageObjects::Pages::AdminExternalAiAgent::AGENTS_PATH}/#{agent.id}/external",
    )
    admin_until =
      I18n
        .t("#{i18n_prefix}.setup.roles.until.admin")
        .split("%{date}", -1)
        .map { |part| Regexp.escape(part) }
        .join(".+")
    expect(editor).to have_setup_text(Regexp.new(admin_until))
    expect(editor).to have_setup_text(
      I18n.t("#{i18n_prefix}.setup.account_detail", level: bot.reload.trust_level),
    )
    expect(editor).to have_no_generated_key

    editor.open_disconnect
    expect(editor.disconnect_form.field("revoke_roles")).to be_checked
    editor.disconnect_form.submit
    expect(page).to have_current_path(PageObjects::Pages::AdminExternalAiAgent::AGENTS_PATH)
    PageObjects::Pages::AdminBotRoles.new.visit_bot(bot)
    expect(PageObjects::Pages::AdminBotRoles.new).to have_managed_admin(I18n.t("js.no_value"))
  end

  it "offers to cancel a pending admin request on disconnect even when no role is active" do
    bot = Fabricate(:bot, interactive_bot: true)
    agent = Fabricate(:ai_agent, external_bot: true, user: bot)
    editor.visit_agent(agent)
    editor.open_admin_grant.submit
    PageObjects::Pages::AdminBotRoles.new.dismiss_email_notice
    expect(editor).to have_setup_text(I18n.t("#{i18n_prefix}.setup.roles.pending"))

    editor.open_disconnect
    expect(editor.disconnect_form.field("cancel_pending_admin")).to be_checked
    expect(editor.disconnect_form).to have_no_field_with_name("revoke_roles")
    editor.disconnect_form.submit

    expect(page).to have_current_path(PageObjects::Pages::AdminExternalAiAgent::AGENTS_PATH)
    visit "/admin/users/#{bot.id}/#{bot.username}"
    expect(PageObjects::Pages::AdminBotRoles.new).to have_no_pending_admin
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
    expect(editor).to have_setup_text(I18n.t("#{i18n_prefix}.no_api_key"))
    editor.generate_key
    expect(editor.generated_key).to match(/\A\w{32,}\z/)
    expect(editor).to have_setup_text(I18n.t("#{i18n_prefix}.setup.keys", count: 1))

    page.refresh
    expect(editor).to have_instructions_step
    expect(editor).to have_no_generated_key
    editor.open_disconnect
    editor.disconnect_form.field("revoke_api_keys").check
    editor.disconnect_form.submit

    expect(page).to have_current_path(PageObjects::Pages::AdminExternalAiAgent::AGENTS_PATH)
    expect(editor).to have_no_agent_row(agent)
    visit "/admin/api/keys?username=#{bot.username}"
    expect(page).to have_css(".status-label.--inactive", text: I18n.t("admin_js.admin.api.revoked"))
  end
end
