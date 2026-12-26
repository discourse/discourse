# frozen_string_literal: true

require "rotp"

RSpec.describe "Connect an external AI bot" do
  fab!(:admin) { Fabricate(:admin, refresh_auto_groups: true) }

  let(:cdp) { PageObjects::CDP.new }
  let(:editor) { PageObjects::Pages::AdminExternalAiAgent.new }
  let(:conversations) { PageObjects::Components::AiPmHomepage.new }
  let(:topic_page) { PageObjects::Pages::Topic.new }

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
    expect(instructions).to include("Api-Key: <your bot API key>")
    expect(instructions).not_to include(key)
    expect(editor).to have_setup_text("Instructions copied")
    editor.copy_key
    expect(cdp.read_clipboard).to eq(key)

    agent = AiAgent.find_by!(name: "Onboarding helper")
    expect(editor).to have_setup_text("AI bot is turned off")
    editor.enable_feature
    expect(editor).to have_setup_text("AI bot is on")

    editor.talk
    expect(page).to have_current_path("/discourse-ai/ai-bot/conversations?agent=onboarding-helper")
    expect(conversations).to have_selected_agent("Onboarding helper")
    question = "Can you help me get started with this forum?"
    conversations.input.fill_in(with: question)
    conversations.submit
    expect(topic_page).to have_post_content(post_number: 1, content: question)

    topic = Post.find_by!(raw: question).topic
    reply = "Yes, take a look at the community guidelines first."
    PostCreator.create!(agent.user, topic_id: topic.id, raw: reply)
    expect(topic_page).to have_post_content(post_number: 2, content: reply)

    editor.visit_agent(agent)
    expect(editor).to have_setup_text("Last post")
    expect(editor).to have_setup_text("Instructions copied")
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
    expect(editor).to have_setup_text("Admin until")
    expect(editor).to have_setup_text("Active and interactive")
    expect(editor).to have_no_generated_key

    editor.open_disconnect
    expect(editor.disconnect_form.field("revoke_roles")).to be_checked
    editor.disconnect_form.submit
    expect(page).to have_current_path(PageObjects::Pages::AdminExternalAiAgent::AGENTS_PATH)
    PageObjects::Pages::AdminBotRoles.new.visit_bot(bot)
    expect(PageObjects::Pages::AdminBotRoles.new).to have_managed_admin("No")
  end

  it "offers to cancel a pending admin request on disconnect even when no role is active" do
    bot = Fabricate(:bot, interactive_bot: true)
    agent = Fabricate(:ai_agent, external_bot: true, user: bot)
    editor.visit_agent(agent)
    editor.open_admin_grant.submit
    PageObjects::Pages::AdminBotRoles.new.dismiss_email_notice
    expect(editor).to have_setup_text("Waiting for email confirmation")

    editor.open_disconnect
    expect(editor.disconnect_form.field("cancel_pending_admin")).to be_checked
    expect(editor.disconnect_form).to have_no_field_with_name("revoke_roles")
    editor.disconnect_form.submit

    expect(page).to have_current_path(PageObjects::Pages::AdminExternalAiAgent::AGENTS_PATH)
    visit "/admin/users/#{bot.id}/#{bot.username}"
    expect(PageObjects::Pages::AdminBotRoles.new).to have_no_pending_admin
  end
end
