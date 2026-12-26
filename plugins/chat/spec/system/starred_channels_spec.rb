# frozen_string_literal: true

RSpec.describe "Starred channels" do
  fab!(:current_user, :user)

  let(:chat_page) { PageObjects::Pages::Chat.new }
  let(:sidebar) { PageObjects::Pages::Sidebar.new }

  before do
    chat_system_bootstrap
    SiteSetting.navigation_menu = "sidebar"
    sign_in(current_user)
  end

  context "when starring a channel" do
    fab!(:channel_1) { Fabricate(:category_channel, name: "Channel A") }
    fab!(:channel_2) { Fabricate(:category_channel, name: "Channel B") }

    before do
      channel_1.add(current_user)
      channel_2.add(current_user)
    end

    it "moves a starred channel to the Starred Channels section after reload" do
      visit("/")

      expect(page).to have_no_css("#sidebar-section-content-chat-starred-channels")
      expect(page.find("#sidebar-section-content-chat-channels li:nth-child(1)")).to have_css(
        ".channel-#{channel_1.id}",
      )

      chat_page.visit_channel(channel_1)

      membership = channel_1.membership_for(current_user)

      expect(page).to have_css(".c-navbar__star-channel-button .d-icon-far-star")
      find(".c-navbar__star-channel-button").click
      expect(page).to have_css(".c-navbar__star-channel-button.--starred .d-icon-star")
      expect(membership.reload.starred).to eq(true)

      visit("/")

      expect(
        page.find("#sidebar-section-content-chat-starred-channels li:nth-child(1)"),
      ).to have_css(".channel-#{channel_1.id}")
      expect(page.find("#sidebar-section-content-chat-channels")).to have_no_css(
        ".channel-#{channel_1.id}",
      )
      expect(page.find("#sidebar-section-content-chat-channels")).to have_css(
        ".channel-#{channel_2.id}",
      )
    end
  end

  context "when starring multiple channels" do
    fab!(:channel_1) { Fabricate(:category_channel, name: "Channel C") }
    fab!(:channel_2) { Fabricate(:category_channel, name: "Channel A") }
    fab!(:channel_3) { Fabricate(:category_channel, name: "Channel B") }

    before do
      channel_1.add(current_user)
      channel_2.add(current_user)
      channel_3.add(current_user)
    end

    it "sorts starred channels alphabetically by slug in the Starred Channels section" do
      channel_1.membership_for(current_user).update!(starred: true)
      channel_2.membership_for(current_user).update!(starred: true)
      channel_3.membership_for(current_user).update!(starred: true)

      visit("/")

      expect(
        page.find("#sidebar-section-content-chat-starred-channels li:nth-child(1)"),
      ).to have_css(".channel-#{channel_2.id}")
      expect(
        page.find("#sidebar-section-content-chat-starred-channels li:nth-child(2)"),
      ).to have_css(".channel-#{channel_3.id}")
      expect(
        page.find("#sidebar-section-content-chat-starred-channels li:nth-child(3)"),
      ).to have_css(".channel-#{channel_1.id}")
    end

    it "shows unstarred channels in the regular Channels section" do
      channel_1.membership_for(current_user).update!(starred: true)

      visit("/")

      expect(page.find("#sidebar-section-content-chat-starred-channels")).to have_css(
        ".channel-#{channel_1.id}",
      )

      expect(page.find("#sidebar-section-content-chat-channels")).to have_no_css(
        ".channel-#{channel_1.id}",
      )
      expect(page.find("#sidebar-section-content-chat-channels li:nth-child(1)")).to have_css(
        ".channel-#{channel_2.id}",
      )
      expect(page.find("#sidebar-section-content-chat-channels li:nth-child(2)")).to have_css(
        ".channel-#{channel_3.id}",
      )
    end
  end

  context "when unstarring a channel" do
    fab!(:channel_1) { Fabricate(:category_channel, name: "Channel A") }
    fab!(:channel_2) { Fabricate(:category_channel, name: "Channel B") }

    before do
      channel_1.add(current_user)
      channel_2.add(current_user)

      channel_1.membership_for(current_user).update!(starred: true)
    end

    it "moves the channel from Starred Channels to regular Channels section" do
      visit("/")

      expect(page.find("#sidebar-section-content-chat-starred-channels")).to have_css(
        ".channel-#{channel_1.id}",
      )
      expect(page.find("#sidebar-section-content-chat-channels")).to have_no_css(
        ".channel-#{channel_1.id}",
      )

      chat_page.visit_channel(channel_1)

      membership = channel_1.membership_for(current_user)

      expect(page).to have_css(".c-navbar__star-channel-button.--starred .d-icon-star")
      find(".c-navbar__star-channel-button").click
      expect(page).to have_css(".c-navbar__star-channel-button .d-icon-far-star")
      expect(page).to have_no_css(".c-navbar__star-channel-button.--starred")
      expect(membership.reload.starred).to eq(false)

      visit("/")

      expect(page).to have_no_css("#sidebar-section-content-chat-starred-channels")
      expect(page.find("#sidebar-section-content-chat-channels li:nth-child(1)")).to have_css(
        ".channel-#{channel_1.id}",
      )
    end
  end

  context "when all channels are starred" do
    fab!(:channel_1) { Fabricate(:category_channel, name: "Channel A") }
    fab!(:channel_2) { Fabricate(:category_channel, name: "Channel B") }

    before do
      channel_1.add(current_user)
      channel_2.add(current_user)

      channel_1.membership_for(current_user).update!(starred: true)
      channel_2.membership_for(current_user).update!(starred: true)
    end

    it "shows only the Starred Channels section" do
      visit("/")

      expect(page.find("#sidebar-section-content-chat-starred-channels")).to have_css(
        ".channel-#{channel_1.id}",
      )
      expect(page.find("#sidebar-section-content-chat-starred-channels")).to have_css(
        ".channel-#{channel_2.id}",
      )
    end
  end
end
