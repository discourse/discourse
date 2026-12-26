# frozen_string_literal: true

RSpec.describe "Chat channel sidebar context menu" do
  fab!(:current_user, :user)
  fab!(:channel_1, :chat_channel)

  let(:chat_page) { PageObjects::Pages::Chat.new }
  let(:chat_sidebar_page) { PageObjects::Pages::ChatSidebar.new }

  before do
    chat_system_bootstrap
    channel_1.add(current_user)
    sign_in(current_user)
  end

  context "when changing notification settings" do
    it "switches notifications to never and back to mentions" do
      chat_page.visit_channel(channel_1)
      membership = channel_1.membership_for(current_user)

      %w[never mention].each do |level|
        chat_sidebar_page.open_notification_settings(channel_1)
        chat_sidebar_page.set_notification_level(level)

        expect(membership.reload.notification_level).to eq(level)
      end
    end

    it "changes notification level to always" do
      channel_1.membership_for(current_user).update!(notification_level: "never")

      chat_page.visit_channel(channel_1)

      chat_sidebar_page.open_notification_settings(channel_1)
      chat_sidebar_page.set_notification_level("always")

      expect(channel_1.membership_for(current_user).reload.notification_level).to eq("always")
    end

    it "highlights the current notification level" do
      channel_1.membership_for(current_user).update!(notification_level: "mention")

      chat_page.visit_channel(channel_1)

      chat_sidebar_page.open_notification_settings(channel_1)

      expect(chat_sidebar_page).to have_notification_level("mention")
    end
  end

  context "when muting and unmuting a channel" do
    it "mutes an unmuted channel until it is unmuted" do
      chat_page.visit_channel(channel_1)

      chat_sidebar_page.mute_channel(channel_1)

      membership = channel_1.membership_for(current_user).reload
      expect(membership.muted).to eq(true)
      expect(membership.muted_until).to be_nil
    end

    it "mutes a channel for a duration" do
      chat_page.visit_channel(channel_1)

      chat_sidebar_page.mute_channel(channel_1, "1_hour")

      membership = channel_1.membership_for(current_user).reload
      expect(membership.muted).to eq(true)
      expect(membership.muted_until).to be_within(1.minute).of(1.hour.from_now)
    end

    it "shows when a timed mute ends and can remove it" do
      channel_1.membership_for(current_user).update!(muted: true, muted_until: 1.hour.from_now)

      chat_page.visit_channel(channel_1)

      menu = chat_sidebar_page.open_channel_hover_menu(channel_1)

      expect(menu).to have_option(
        ".chat-channel-sidebar-link-menu__unmute-channel .chat-channel-sidebar-link-menu__muted-until",
      )
      menu.option(".chat-channel-sidebar-link-menu__unmute-channel").click
      expect(page).to have_no_css(".chat-channel-sidebar-link-menu__unmute-channel")

      membership = channel_1.membership_for(current_user).reload
      expect(membership.muted).to eq(false)
      expect(membership.muted_until).to be_nil
    end

    it "doesn't show unread indicators when channel is muted" do
      other_user = Fabricate(:user)
      channel_1.add(other_user)

      chat_page.visit_channel(channel_1)

      chat_sidebar_page.mute_channel(channel_1)

      Fabricate(:chat_message_with_service, chat_channel: channel_1, user: other_user)

      expect(chat_sidebar_page).to have_no_unread_channel(channel_1)
    end
  end
end
