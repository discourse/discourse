# frozen_string_literal: true

RSpec.describe "Chat channel navbar" do
  fab!(:current_user, :user)
  fab!(:channel) { Fabricate(:chat_channel, threading_enabled: true) }

  let(:chat_page) { PageObjects::Pages::Chat.new }
  let(:drawer_page) { PageObjects::Pages::ChatDrawer.new }

  before do
    SiteSetting.chat_search_enabled = true
    chat_system_bootstrap
    channel.add(current_user)
    message = Fabricate(:chat_message, chat_channel: channel)
    Chat::PinnedMessage.create!(chat_message: message, chat_channel: channel, user: current_user)
    sign_in(current_user)
  end

  it "ends with threads, then the window controls" do
    chat_page.visit_channel(channel)

    expect(page).to have_css(
      ".c-navbar__threads-list-button + .c-navbar__open-drawer-button:last-child",
    )

    chat_page.prefers_drawer
    drawer_page.visit_channel(channel)

    expect(page).to have_css(
      ".c-navbar__threads-list-button + .c-navbar__toggle-drawer-button + .c-navbar__full-page-button + .c-navbar__close-drawer-button:last-child",
    )
  end

  it "keeps the channel menu last, right after threads, on mobile", mobile: true do
    chat_page.visit_channel(channel)

    expect(page).to have_css(".c-navbar__threads-list-button + .c-navbar__pins-btn:last-child")
  end
end
