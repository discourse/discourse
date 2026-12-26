# frozen_string_literal: true

RSpec.describe "User menu notifications | sidebar" do
  fab!(:current_user, :user)

  let(:user_menu) { PageObjects::Components::UserMenu.new }

  before do
    SiteSetting.navigation_menu = "sidebar"
    chat_system_bootstrap
    sign_in(current_user)
    set_subfolder "/discuss"
  end

  context "when chat is unavailable" do
    it "doesn’t show the chat tab when chat is disabled globally or for the user" do
      SiteSetting.chat_enabled = false

      visit("/discuss")
      user_menu.open

      expect(page).to have_no_css("#user-menu-button-chat-notifications")

      # The chat tab does not depend on web fonts, but Playwright waits for them on navigation.
      SiteSetting.base_font = "system"
      SiteSetting.heading_font = "system"
      SiteSetting.chat_enabled = true
      current_user.user_option.update!(chat_enabled: false)

      visit("/discuss")
      user_menu.open

      expect(page).to have_no_css("#user-menu-button-chat-notifications")
    end
  end

  context "when mentioning" do
    fab!(:other_user, :user)
    fab!(:dm_channel_1) { Fabricate(:direct_message_channel, users: [current_user, other_user]) }
    fab!(:channel_1) { Fabricate(:chat_channel, threading_enabled: true) }
    fab!(:group) { Fabricate(:group, mentionable_level: Group::ALIAS_LEVELS[:everyone]) }

    before do
      Jobs.run_immediately!
      channel_1.add(current_user)
      channel_1.add(other_user)
      group.add(current_user)
    end

    it "shows mention notifications for DMs, channels, groups, threads, and @all" do
      dm_message =
        Fabricate(
          :chat_message,
          chat_channel: dm_channel_1,
          user: other_user,
          message: "this is fine @#{current_user.username}",
          use_service: true,
        )
      group_message =
        Fabricate(
          :chat_message,
          chat_channel: channel_1,
          user: other_user,
          message: "this is fine @#{group.name}",
          use_service: true,
        )
      direct_message =
        Fabricate(
          :chat_message,
          chat_channel: channel_1,
          user: other_user,
          message: "this is fine @#{current_user.username}",
          use_service: true,
        )
      thread_message =
        Fabricate(
          :chat_message,
          thread: Fabricate(:chat_thread, channel: channel_1),
          user: other_user,
          message: "this is fine in a thread @#{current_user.username}",
          use_service: true,
        )
      all_message =
        Fabricate(
          :chat_message,
          chat_channel: channel_1,
          user: other_user,
          message: "this is fine @all",
          use_service: true,
        )

      visit("/discuss")

      find(".header-dropdown-toggle.current-user").click
      within("#user-menu-button-chat-notifications") do |panel|
        expect(panel).to have_content(5)
        panel.click
      end

      notifications = find("#quick-access-chat-notifications")
      expect(notifications).to have_link(
        I18n.t("js.notifications.popup.direct_message_chat_mention.direct"),
        href: "/discuss/chat/c/-/#{dm_channel_1.id}/#{dm_message.id}",
      )
      expect(notifications).to have_link(
        I18n.t(
          "js.notifications.popup.chat_mention.other_plain",
          identifier: "@#{group.name}",
          channel: channel_1.name,
        ),
        href: "/discuss/chat/c/#{channel_1.slug}/#{channel_1.id}/#{group_message.id}",
      )
      expect(notifications).to have_link(
        I18n.t("js.notifications.popup.chat_mention.direct", channel: channel_1.name),
        href: "/discuss/chat/c/#{channel_1.slug}/#{channel_1.id}/#{direct_message.id}",
      )
      expect(notifications).to have_link(
        I18n.t("js.notifications.popup.chat_mention.direct", channel: channel_1.name),
        href: "/discuss/chat/c/#{channel_1.slug}/#{channel_1.id}/t/#{thread_message.thread_id}",
      )
      expect(notifications).to have_link(
        I18n.t(
          "js.notifications.popup.chat_mention.other_plain",
          identifier: "@all",
          channel: channel_1.name,
        ),
        href: "/discuss/chat/c/#{channel_1.slug}/#{channel_1.id}/#{all_message.id}",
      )
    end
  end

  context "when invited to a channel" do
    fab!(:channel_1, :chat_channel)

    before do
      Chat::InviteUsersToChannel.call(
        guardian: Guardian.new(Fabricate(:admin)),
        params: {
          channel_id: channel_1.id,
          user_ids: [current_user.id],
        },
      )
    end

    it "shows an invitation notification" do
      visit("/discuss")
      user_menu.open

      expect(page).to have_css("#user-menu-button-chat-notifications", text: "1")
      expect(page).to have_css("#quick-access-all-notifications .chat-invitation.unread")
    end
  end
end
