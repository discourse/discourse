# frozen_string_literal: true

RSpec.describe "Navigation" do
  fab!(:topic)
  fab!(:post) { Fabricate(:post, topic: topic) }
  fab!(:current_user, :admin)
  fab!(:category_channel)
  fab!(:category_channel_2, :category_channel)
  fab!(:message) { Fabricate(:chat_message, chat_channel: category_channel) }
  let(:chat_page) { PageObjects::Pages::Chat.new }
  let(:thread_page) { PageObjects::Pages::ChatThread.new }
  let(:thread_list_page) { PageObjects::Components::Chat::ThreadList.new }
  let(:channel_page) { PageObjects::Pages::ChatChannel.new }
  let(:side_panel_page) { PageObjects::Pages::ChatSidePanel.new }
  let(:sidebar_page) { PageObjects::Pages::ChatSidebar.new }
  let(:sidebar_component) { PageObjects::Components::NavigationMenu::Sidebar.new }
  let(:chat_drawer_page) { PageObjects::Pages::ChatDrawer.new }

  before do
    # a new admin gets the onboarding checklist over the channel, where it can
    # cover the messages these specs click
    SiteSetting.enable_site_owner_onboarding = false
    current_user.upsert_custom_fields(::Chat::LAST_CHAT_CHANNEL_ID => category_channel.id)
    chat_system_bootstrap(current_user, [category_channel, category_channel_2])
    current_user.user_option.update(
      chat_separate_sidebar_mode: UserOption.chat_separate_sidebar_modes[:never],
    )
    sign_in(current_user)
  end

  context "when navigating chat on mobile" do
    it "shows linked chat title, back to forum link, and navigates back to channels tab",
       mobile: true do
      visit("/")
      chat_page.open_from_header

      expect(page).to have_title(I18n.t("js.chat.heading"))
      expect(page).to have_css("a.c-heading[href='#{chat_path}']")
      expect(page).to have_no_css(".search-dropdown")
      expect(page).to have_no_css(".hamburger-dropdown")

      chat_page.visit_channel(category_channel_2)
      chat_page.back_to_channels_list
      expect(page).to have_current_path("/chat/channels")

      visit("/")
      click_link(topic.title)
      expect(page).to have_css(".fancy-title")

      chat_page.open_from_header
      expect(page).to have_title(I18n.t("js.chat.heading"))
      expect(page).to have_css(".back-to-forum[href='#{topic.relative_url}']")
    end
  end

  it "handles /chat, desktop redirect for /chat/channels, drawer index, preferred modes, and full page collapse" do
    chat_page.open
    expect(page).to have_current_path(chat.channel_path(category_channel.slug, category_channel.id))

    chat_page.minimize_full_page
    expect(page).to have_current_path("/latest")
    expect(page).to have_css(".chat-drawer.is-expanded")

    visit("/chat/channels")
    expect(page).to have_current_path(chat.channel_path(category_channel.slug, category_channel.id))

    visit("/")
    chat_page.open_from_header
    expect(page).to have_css(".chat-drawer.is-expanded")

    chat_drawer_page.open_channel(category_channel_2)
    expect(chat_drawer_page).to have_open_channel(category_channel_2)

    chat_page.open_from_header
    expect(chat_drawer_page).to have_open_channels
    expect(page).to have_no_css(".chat-drawer .chat-channel[data-id='#{category_channel_2.id}']")

    chat_drawer_page.maximize
    expect(page).to have_current_path(chat.channel_path(category_channel.slug, category_channel.id))
    expect(page).to have_css(".chat-message-container[data-id='#{message.id}']")

    visit("/")
    chat_page.open_from_header
    expect(page).to have_current_path(chat.channel_path(category_channel.slug, category_channel.id))

    chat_page.minimize_full_page
    expect(page).to have_css(".chat-drawer.is-expanded")

    visit("/t/-/#{topic.id}")
    chat_page.open_from_header
    chat_drawer_page.maximize
    chat_page.minimize_full_page

    expect(page).to have_current_path("/t/#{topic.slug}/#{topic.id}")
    expect(page).to have_css(".chat-message-container[data-id='#{message.id}']")
  end

  context "when opening a thread" do
    fab!(:thread) { chat_thread_with_replies(channel: category_channel) }

    before do
      category_channel.update!(threading_enabled: true)
      thread.add(current_user)
    end

    it "navigates between channel, thread list, thread, and settings on desktop" do
      chat_page.visit_threads_list(category_channel)
      expect(thread_list_page).to have_loaded
      thread_list_page.open_thread(thread)
      expect(side_panel_page).to have_open_thread(thread)
      thread_page.back_to_thread_list(category_channel)
      expect(page).to have_current_path("#{category_channel.relative_url}/t")
      expect(thread_list_page).to have_loaded

      chat_page.visit_channel(category_channel)
      channel_page.message_thread_indicator(thread.original_message).click
      expect(side_panel_page).to have_open_thread(thread)
      thread_page.back_to_thread_list(category_channel)
      expect(page).to have_current_path("#{category_channel.relative_url}/t")
      expect(thread_list_page).to have_loaded

      chat_page.visit_thread(thread)
      find(".c-navbar__channel-title").click
      expect(page).to have_no_selector(".main-chat-outlet.has-side-panel-expanded")
    end

    context "for mobile" do
      fab!(:thread_2) { chat_thread_with_replies(channel: category_channel) }

      it "navigates back from threads to thread list, channel, and unread thread list",
         mobile: true do
        chat_page.visit_channel(category_channel)
        channel_page.open_thread_list
        expect(thread_list_page).to have_loaded
        thread_list_page.open_thread(thread)
        expect(side_panel_page).to have_open_thread(thread)
        thread_page.back_to_thread_list(category_channel)
        expect(page).to have_current_path("#{category_channel.relative_url}/t")
        expect(thread_list_page).to have_loaded

        chat_page.visit_channel(category_channel)
        channel_page.message_thread_indicator(thread.original_message).click
        expect(side_panel_page).to have_open_thread(thread)
        thread_page.back_to_channel(category_channel)
        expect(page).to have_current_path("#{category_channel.relative_url}")
        expect(side_panel_page).to be_closed

        channel_page.message_thread_indicator(thread.original_message).click
        expect(side_panel_page).to have_open_thread(thread)
        thread_page.send_message
        thread_page.back_to_channel(category_channel)
        channel_page.message_thread_indicator(thread_2.original_message).click
        expect(side_panel_page).to have_open_thread(thread_2)
        Fabricate(:chat_message, thread: thread, use_service: true)

        expect(thread_page).to have_unread_list_indicator(count: 1)
        thread_page.back_to_thread_list(category_channel)
        expect(page).to have_current_path("#{category_channel.relative_url}/t")
      end
    end
  end

  context "when public channels are disabled" do
    before { SiteSetting.enable_public_channels = false }

    it "only shows dms in drawer and desktop" do
      visit("/")
      chat_page.open_from_header

      expect(page).to have_css(".direct-message-channels.center-empty-channels-list")
      expect(chat_page).to have_no_messages

      chat_page.prefers_full_page
      visit("/")
      chat_page.open_from_header

      expect(chat_page).to have_no_messages
      expect(page).to have_css(".c-routes.--direct-messages")
    end
  end

  context "when sidebar is configured as the navigation menu" do
    before { SiteSetting.navigation_menu = "sidebar" }

    it "opens channels in drawer, activates sidebar links, browses, and re-opens on the last channel" do
      visit("/t/-/#{topic.id}")
      chat_page.open_from_header
      chat_drawer_page.close
      sidebar_component.click_link(category_channel.name)
      expect(page).to have_css(".chat-message-container[data-id='#{message.id}']")

      visit("/")
      chat_page.open_from_header
      sidebar_component.click_section_link(category_channel.name)
      expect(sidebar_component).to have_section_link(category_channel.name, active: true)

      chat_drawer_page.close
      expect(sidebar_component).to have_no_section_link(category_channel.name, active: true)

      chat_page.open_from_header
      sidebar_page.open_browse
      expect(chat_drawer_page.browse).to have_channel(name: category_channel.name)

      visit("/")
      chat_page.open_from_header
      chat_drawer_page.open_channel(category_channel_2)
      chat_drawer_page.back
      chat_drawer_page.close
      chat_page.open_from_header

      expect(page).to have_current_path("/")
      expect(page).to have_css(".chat-drawer.is-expanded")
      expect(page).to have_content(category_channel_2.title)
    end

    context "with full page preferred" do
      before do
        # Stored before the first boot so the app starts with full page preferred.
        chat_page.prefers_full_page
        visit("/")
      end

      it "opens the draft composer and sidebar channels in full page" do
        chat_page.open_new_message
        expect(chat_page.message_creator).to be_opened
        page.send_keys(:escape)

        sidebar_component.click_link(category_channel.name)
        expect(page).to have_current_path(category_channel.relative_url)
      end
    end

    context "when navigating channels in full page with sidebar" do
      fab!(:other_user, :user)
      fab!(:dm_channel) { Fabricate(:direct_message_channel, users: [current_user, other_user]) }

      it "tracks active sidebar link, channel settings back button, logo deactivation, and re-open target" do
        chat_page.visit_channel(category_channel)
        expect(sidebar_component).to have_section_link(category_channel.name, active: true)

        chat_page.visit_channel(dm_channel)
        expect(sidebar_component).to have_section_link(other_user.username, active: true)

        sidebar_component.click_section_link(category_channel.name)
        expect(sidebar_component).to have_section_link(category_channel.name, active: true)
        expect(sidebar_component).to have_one_active_section_link

        click_logo
        expect(sidebar_component).to have_no_section_link(category_channel.name, active: true)

        visit("/chat/c/#{category_channel.slug}/#{category_channel.id}/info/settings")
        find(".c-navbar__back-button").click
        expect(page).to have_content(message.message)

        chat_channel_path = chat.channel_path(category_channel_2.slug, category_channel_2.id)
        visit("/")
        chat_page.open_from_header
        chat_drawer_page.maximize
        sidebar_page.open_channel(category_channel_2)
        click_logo

        expect(chat_page).to have_header_href(chat_channel_path)

        chat_page.open_from_header
        expect(page).to have_current_path(chat_channel_path)
        expect(page).to have_content(category_channel_2.title)
      end
    end

    context "when exiting a thread for homepage" do
      fab!(:thread) { Fabricate(:chat_thread, channel: category_channel) }

      before do
        current_user.user_option.update(
          chat_separate_sidebar_mode: UserOption.chat_separate_sidebar_modes[:always],
        )
        chat_page.prefers_full_page
        category_channel.update!(threading_enabled: true)
        thread.add(current_user)
      end

      it "correctly shows the thread panel" do
        chat_page.visit_thread(thread)

        expect(side_panel_page).to have_open_thread(thread)

        click_logo
        sidebar_component.switch_to_chat

        expect(side_panel_page).to have_open_thread(thread)
      end
    end
  end
end
