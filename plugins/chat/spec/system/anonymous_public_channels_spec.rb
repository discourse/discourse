# frozen_string_literal: true

RSpec.describe "Anonymous public chat channels" do
  fab!(:public_channel) { Fabricate(:category_channel, name: "general") }
  fab!(:private_channel, :private_category_channel)
  fab!(:existing_message) do
    Fabricate(
      :chat_message,
      chat_channel: public_channel,
      message: "Existing public channel update",
    )
  end

  let(:chat_page) { PageObjects::Pages::Chat.new }
  let(:channel_page) { PageObjects::Pages::ChatChannel.new }
  let(:thread_page) { PageObjects::Pages::ChatThread.new }
  let(:chat_drawer_page) { PageObjects::Pages::ChatDrawer.new }
  let(:chat_sidebar_page) { PageObjects::Pages::ChatSidebar.new }
  let(:login_page) { PageObjects::Pages::Login.new }
  let(:sidebar) { PageObjects::Components::NavigationMenu::Sidebar.new }

  let(:anonymous_flag_modal) { PageObjects::Modals::AnonymousFlag.new }
  let(:cdp) { PageObjects::CDP.new }
  let(:expected_description) do
    ActionView::Base.full_sanitizer.sanitize(
      I18n.t(
        "js.chat.anonymous_flagging.description",
        email: "contact@example.com",
        channel_title: public_channel.title,
        url: "#{Discourse.base_url}/chat/c/-/#{public_channel.id}/#{existing_message.id}",
      ),
    )
  end

  before do
    chat_system_bootstrap
    SiteSetting.chat_allowed_groups =
      "#{Group::AUTO_GROUPS[:everyone]}|#{Group::AUTO_GROUPS[:anonymous_users]}"
  end

  it "lets visitors read public channels, use sidebar and drawer modes, copy links, and email reports" do
    SiteSetting.navigation_menu = "sidebar"
    SiteSetting.contact_email = "contact@example.com"

    visit("/")
    expect(sidebar).to have_section("community")

    chat_page.visit_channels
    expect(page).to have_current_path("/chat/channels")
    expect(chat_page).to have_public_channel(public_channel)
    expect(chat_page).to have_no_public_channel(private_channel)
    expect(chat_page).to have_no_channel_list_options_button
    expect(sidebar).to have_section("community")

    chat_page.open_public_channel(public_channel)
    expect(channel_page.messages).to have_message(
      id: existing_message.id,
      text: "Existing public channel update",
    )
    expect(channel_page).to have_anonymous_preview_card
    expect(channel_page).to have_no_composer
    expect(channel_page).to have_no_search_button
    expect(channel_page).to have_no_star_button

    cdp.allow_clipboard
    message = channel_page.hover_message(existing_message)
    within(message.find(".chat-message-actions")) do
      expect(page).to have_no_css(".more-buttons")
      expect(page).to have_no_button(I18n.t("js.chat.flag"))
      click_button(I18n.t("js.chat.copy_link"))
    end
    cdp.clipboard_has_text?("/chat/c/-/#{public_channel.id}/#{existing_message.id}", strict: false)

    channel_page.click_preview_card_login
    expect(login_page).to be_open

    visit("/chat/browse/open")
    expect(page).to have_current_path("/chat/channels")

    visit("/")
    chat_page.prefers_drawer
    expect(chat_sidebar_page).to have_channel(public_channel)
    expect(chat_sidebar_page).to have_no_channel(private_channel)

    chat_sidebar_page.open_channel(public_channel)
    expect(chat_drawer_page).to have_open_channel(public_channel)

    chat_drawer_page.click_preview_card_login
    expect(login_page).to be_open

    SiteSetting.chat_separate_sidebar_mode = "always"
    visit("/")
    expect(sidebar).to have_section("community")

    chat_page.visit_channels
    expect(page).to have_current_path("/chat/channels")
    expect(chat_sidebar_page).to have_channel(public_channel)
    expect(sidebar).to have_no_section("community")

    SiteSetting.allow_all_users_to_flag_illegal_content = true
    chat_page.visit_channel(public_channel)
    message = channel_page.hover_message(existing_message)
    within(message.find(".chat-message-actions")) do
      expect(page).to have_no_css(".more-buttons")
      expect(page).to have_button(I18n.t("js.chat.copy_link"))
      click_button(I18n.t("js.chat.flag"))
    end
    expect(anonymous_flag_modal.body).to have_content(expected_description)
  end

  it "lets visitors on mobile email a report", mobile: true do
    SiteSetting.contact_email = "contact@example.com"
    SiteSetting.allow_all_users_to_flag_illegal_content = true

    chat_page.visit_channel(public_channel)
    channel_page.messages.flag(existing_message)

    expect(anonymous_flag_modal.body).to have_content(expected_description)
  end

  it "renders threaded public channels and lets visitors jump to the original message" do
    public_channel.update!(threading_enabled: true)
    thread = Fabricate(:chat_thread, channel: public_channel, original_message: existing_message)

    chat_page.visit_channels
    expect(chat_page).to have_public_channel(public_channel)

    chat_page.visit_thread(thread)
    thread_page.open_original_message

    expect(channel_page.messages).to have_message(id: thread.original_message.id, highlighted: true)
  end
end
