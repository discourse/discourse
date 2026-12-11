# frozen_string_literal: true

RSpec.describe "Chat with mobile tab bar", mobile: true do
  fab!(:current_user, :user)
  fab!(:channel_1) { Fabricate(:category_channel, name: "Kittens") }

  let(:chat_page) { PageObjects::Pages::Chat.new }
  let(:tab_bar) { PageObjects::Components::MobileTabBar.new }

  before do
    SiteSetting.mobile_footer_navigation = true
    chat_system_bootstrap
    channel_1.add(current_user)
    sign_in(current_user)
  end

  it "shows the channel in the site header and leads back to the channel list and other channels" do
    chat_page.visit_channel(channel_1)

    expect(tab_bar).to have_active_tab("chat")
    expect(page).to have_css(".d-header .c-navbar__channel-title", text: channel_1.name)
    expect(page).to have_no_css(".c-navbar__back-button")
    expect(page).to have_no_css(".back-to-forum")
    expect(page).to have_no_css(".d-header .title--minimized", visible: :visible)

    tab_bar.click_tab("chat")

    expect(page).to have_no_css(".d-header .c-navbar__channel-title")
    expect(page).to have_css(".d-header .title:not(.title--minimized)")
    expect(page).to have_css(".c-footer.--pills .nav-pills #c-footer-channels.active")
    expect(page).to have_no_css(".c-footer__item")

    tab_bar.open_menu

    expect(page).to have_css(
      ".sidebar-hamburger-dropdown .sidebar-section-wrapper[data-section-name='community']",
    )
  end

  it "shows the list options beside the chat tabs and offers new chat first in the create menu" do
    visit("/chat")

    expect(page).to have_css(
      ".c-footer.--pills .c-footer__options .chat-channel-list-options-button",
    )
    expect(page).to have_no_css(".c-routes.--channels > .c-navbar-container")

    tab_bar.click_create

    expect(tab_bar).to have_create_actions(
      I18n.t("js.chat.new_chat"),
      I18n.t("js.mobile_tab_bar.new_topic"),
      I18n.t("js.mobile_tab_bar.new_personal_message"),
    )

    tab_bar.click_create_action(I18n.t("js.chat.new_chat"))

    expect(page).to have_css(".chat-modal-new-message")
  end

  it "keeps the last channel and its browse action above the footer" do
    9.times { Fabricate(:category_channel).add(current_user) }

    chat_page.visit_channels
    expect_last_item_above_footer("#public-channels", ".chat-channel-row")

    chat_page.visit_browse(:open)
    expect_last_item_above_footer(".c-routes.--browse", ".chat-channel-card__cta button")
  end

  it "keeps the last followed thread above the footer" do
    SiteSetting.chat_threads_enabled = true
    channel_1.update!(threading_enabled: true)
    10.times { chat_thread_with_replies(channel: channel_1, original_message_user: current_user) }

    chat_page.visit_user_threads
    expect_last_item_above_footer(".c-routes.--threads .c-list", ".c-user-thread")
  end

  it "keeps the last chat search result above the footer" do
    SiteSetting.chat_search_enabled = true
    SearchIndexer.enable
    10.times do |index|
      message = Fabricate(:chat_message, chat_channel: channel_1, message: "Kittens #{index}")
      SearchIndexer.index(message)
    end

    visit("/chat/search?q=kittens")
    expect_last_item_above_footer(".c-search", ".chat-message-search-entry")
  ensure
    SearchIndexer.disable
  end

  it "keeps the last channel member above the footer" do
    14.times { channel_1.add(Fabricate(:user)) }
    Jobs::Chat::UpdateChannelUserCount.new.execute(chat_channel_id: channel_1.id)

    chat_page.visit_channel_members(channel_1)
    expect_last_item_above_footer(".c-routes.--channel-info", ".c-channel-members__list-item")
  end

  it "shows the user their unread direct messages on the chat tab" do
    other_user = Fabricate(:user)
    dm_channel = Fabricate(:direct_message_channel, users: [current_user, other_user])
    message = Fabricate(:chat_message, chat_channel: dm_channel, user: other_user)
    dm_channel.update!(last_message: message)
    dm_channel.membership_for(other_user).update!(last_read_message: message)

    visit("/latest")

    expect(page).to have_css(
      ".mobile-tab-bar__tab[data-key='chat'] .mobile-tab-bar__badge .chat-channel-unread-indicator",
    )
  end

  it "keeps chat search in the site header rather than among the chat tabs" do
    SiteSetting.chat_search_enabled = true

    visit("/chat")

    expect(page).to have_css(".c-footer.--pills")
    expect(page).to have_no_css("#c-footer-search")

    find(".d-header .c-header__search .search-dropdown button").click

    expect(page).to have_current_path("/chat/search")
  end

  it "searches a channel from the site's own search icon in the header" do
    SiteSetting.chat_search_enabled = true

    chat_page.visit_channel(channel_1)

    expect(page).to have_no_css(".c-navbar__filter")

    find(".d-header .c-navbar .search-dropdown button").click

    expect(page).to have_css(".chat-channel__filter-bar")
    expect(page).to have_css(".d-header .c-navbar .search-dropdown.active")

    find(".d-header .c-navbar .search-dropdown button").click

    expect(page).to have_no_css(".chat-channel__filter-bar")
  end

  it "keeps the list's options for a member with only the channels to view" do
    SiteSetting.chat_threads_enabled = false
    SiteSetting.direct_message_enabled_groups = Group::AUTO_GROUPS[:staff]

    visit("/chat")

    expect(chat_page).to have_channels_heading
    expect(tab_bar).to have_no_views

    menu = chat_page.open_channel_list_options

    expect(menu).to have_option("[data-menu-option-id='filterChannels']")
  end

  it "leaves starting chats to the create button rather than the list options" do
    Fabricate(:direct_message_channel, users: [current_user, Fabricate(:user)])

    visit("/chat/direct-messages")
    find(".c-footer__options .chat-channel-list-options-button").click

    expect(page).to have_css("[data-menu-option-id='filterChannels']")
    expect(page).to have_no_css("[data-menu-option-id='startDm']")
    expect(page).to have_no_css("[data-menu-option-id='startGroupChat']")
  end

  it "takes the user from chat as the homepage to the forum's topic list" do
    SiteSetting.top_menu = "latest|new|top|categories"
    SiteSetting.default_homepage = "chat"
    SiteSetting.chat_homepage_channel = channel_1.id

    visit("/")

    expect(tab_bar).to have_active_tab("chat")

    tab_bar.click_tab("main")

    expect(page).to have_current_path("/latest")
    expect(tab_bar).to have_active_tab("main")
  end

  def expect_last_item_above_footer(list_selector, item_selector)
    list = find(list_selector)
    last_item = list.all(item_selector, minimum: 1).last
    list.scroll_to(:bottom)

    rect = last_item.rect
    expect(rect["y"] + rect["height"]).to be <= find(".mobile-tab-bar").rect["y"]
  end
end
