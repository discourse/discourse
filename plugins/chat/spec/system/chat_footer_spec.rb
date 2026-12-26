# frozen_string_literal: true

RSpec.describe "Mobile Chat footer", mobile: true do
  fab!(:current_user, :user)
  fab!(:other_user, :user)
  fab!(:channel) { Fabricate(:chat_channel, threading_enabled: true) }
  fab!(:message) { Fabricate(:chat_message, chat_channel: channel, user: current_user) }
  fab!(:other_membership) { channel.add(other_user) }
  let(:chat_page) { PageObjects::Pages::Chat.new }

  before do
    chat_system_bootstrap
    sign_in(current_user)
    channel.add(current_user)
  end

  context "with multiple tabs" do
    it "shows footer, redirects to channels tab, and hides footer when a channel is open" do
      SiteSetting.chat_threads_enabled = false

      visit("/")
      chat_page.open_from_header

      expect(page).to have_current_path("/chat/channels")
      expect(page).to have_css(".c-footer")
      expect(page).to have_css(".c-footer__item", count: 3)
      expect(page).to have_css("#c-footer-direct-messages")
      expect(page).to have_css("#c-footer-channels")

      chat_page.visit_channel(channel)

      expect(page).to have_no_css(".c-footer")
    end

    it "shows threads tab only when user is a member of a channel with viewable threads" do
      other_channel = Fabricate(:chat_channel, threading_enabled: false)
      other_channel.add(current_user)
      channel.remove(current_user)
      SiteSetting.chat_threads_enabled = true

      visit("/")
      chat_page.open_from_header

      expect(page).to have_css(".c-footer")
      expect(page).to have_no_css("#c-footer-threads")

      channel.add(current_user)
      chat_thread_with_replies(
        channel: channel,
        original_message: message,
        reply_users: [other_user],
      )

      visit("/")
      chat_page.open_from_header

      expect(page).to have_css(".c-footer")
      expect(page).to have_css("#c-footer-threads")
    end
  end

  context "with only 1 tab" do
    before do
      SiteSetting.chat_threads_enabled = false
      SiteSetting.direct_message_enabled_groups = "3" # staff only
    end

    it "opens the channels page without a footer" do
      visit("/")
      chat_page.open_from_header

      expect(page).to have_current_path("/chat/channels")
      expect(page).to have_no_css(".c-footer")
    end
  end

  describe "badges" do
    context "for channels" do
      it "shows unread indicator for messages and urgent indicator for mentions" do
        Jobs.run_immediately!
        Fabricate(:chat_message, chat_channel: channel)

        visit("/")
        chat_page.open_from_header

        expect(page).to have_css("#c-footer-channels .c-unread-indicator")
        expect(page).to have_no_css("#c-footer-channels .c-unread-indicator.-urgent")

        Fabricate(
          :chat_message_with_service,
          chat_channel: channel,
          message: "hello @#{current_user.username}",
          user: other_user,
        )

        expect(page).to have_css("#c-footer-channels .c-unread-indicator.-urgent", text: "1")
      end
    end

    context "for direct messages" do
      fab!(:dm_channel) do
        Fabricate(:direct_message_channel, users: [current_user], threading_enabled: true)
      end
      fab!(:dm_message) { Fabricate(:chat_message, chat_channel: dm_channel, user: current_user) }

      it "shows urgent indicator for direct messages and thread mentions" do
        visit("/")
        chat_page.open_from_header

        expect(page).to have_css("#c-footer-direct-messages .c-unread-indicator.-urgent")

        Jobs.run_immediately!
        SiteSetting.chat_threads_enabled = true
        thread = Fabricate(:chat_thread, channel: dm_channel, original_message: dm_message)
        dm_channel.membership_for(current_user).mark_read!(dm_message.id)
        thread.membership_for(current_user).update!(
          notification_level: ::Chat::NotificationLevels.all[:normal],
        )

        visit("/")
        chat_page.open_from_header

        expect(page).to have_css("#c-footer-direct-messages")
        expect(page).to have_no_css("#c-footer-direct-messages .c-unread-indicator.-urgent")

        Fabricate(
          :chat_message_with_service,
          chat_channel: dm_channel,
          thread: thread,
          message: "hello @#{current_user.username}",
        )

        expect(page).to have_css("#c-footer-direct-messages .c-unread-indicator.-urgent", text: "1")
      end
    end

    context "for my threads" do
      fab!(:thread) { chat_thread_with_replies(channel: channel, original_message: message) }

      before { SiteSetting.chat_threads_enabled = true }

      it "shows unread, urgent, muted, and direct message thread indicators" do
        visit("/")
        chat_page.open_from_header

        expect(page).to have_css("#c-footer-threads .c-unread-indicator")
        expect(page).to have_no_css("#c-footer-threads .c-unread-indicator.-urgent")

        thread.membership_for(current_user).update!(
          notification_level: ::Chat::NotificationLevels.all[:watching],
        )

        visit("/")
        chat_page.open_from_header

        expect(page).to have_css("#c-footer-threads .c-unread-indicator.-urgent")

        thread.membership_for(current_user).update!(
          notification_level: ::Chat::NotificationLevels.all[:tracking],
        )
        channel.membership_for(current_user).update!(muted: true)

        visit("/")
        chat_page.open_from_header

        expect(page).to have_css("#c-footer-threads")
        expect(page).to have_no_css("#c-footer-threads .c-unread-indicator")

        thread.membership_for(current_user).destroy!
        channel.membership_for(current_user).destroy!

        dm_channel =
          Fabricate(
            :direct_message_channel,
            threading_enabled: true,
            users: [current_user, other_user],
          )
        dm_message = Fabricate(:chat_message, chat_channel: dm_channel, user: current_user)
        chat_thread_with_replies(
          channel: dm_channel,
          original_message: dm_message,
          reply_users: [other_user],
        )

        visit("/")
        chat_page.open_from_header

        expect(page).to have_css("#c-footer-threads .c-unread-indicator")
      end
    end
  end
end
