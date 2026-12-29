# frozen_string_literal: true

describe "Thread tracking state | full page" do
  fab!(:current_user, :user)
  fab!(:channel) { Fabricate(:chat_channel, threading_enabled: true) }
  fab!(:other_user, :user)
  fab!(:thread) do
    thread = Fabricate(:chat_thread, channel: channel, original_message_user: other_user)
    channel.add(other_user).mark_read!(thread.original_message_id)
    channel.update_last_message_id!
    thread
  end

  let(:chat_page) { PageObjects::Pages::Chat.new }
  let(:channel_page) { PageObjects::Pages::ChatChannel.new }
  let(:thread_page) { PageObjects::Pages::ChatThread.new }
  let(:channel_threads_page) { PageObjects::Pages::ChatChannelThreads.new }
  let(:thread_list_page) { PageObjects::Components::Chat::ThreadList.new }
  let(:sidebar_page) { PageObjects::Pages::ChatSidebar.new }

  before do
    chat_system_bootstrap(current_user, [channel])
    sign_in(current_user)
    thread.add(current_user)
  end

  context "when the user has unread messages for a thread" do
    fab!(:message_1) do
      Fabricate(:chat_message, chat_channel: channel, thread: thread, user: current_user)
    end
    fab!(:message_2) do
      message = Fabricate(:chat_message, chat_channel: channel, thread: thread, user: other_user)
      thread.membership_for(other_user).mark_read!(message.id)
      thread.update!(replies_count: 2)
      thread.update_last_message_id!
      message
    end

    before { thread.membership_for(current_user).mark_read!(message_1.id) }

    it "does not include threads with deleted original messages in the count of threads with unread messages" do
      thread.original_message.trash!
      chat_page.visit_channel(channel)
      expect(thread_page).to have_no_unread_list_indicator
    end

    it "shows, clears, and updates unread and urgent thread list indicators" do
      chat_page.visit_channel(channel)
      expect(thread_list_page).to have_unread_item(thread.id, count: 1)

      channel_threads_page.close
      expect(channel_page).to have_unread_thread_indicator(count: 1)

      channel_page.open_thread_list
      expect(thread_list_page).to have_unread_item(thread.id, count: 1)

      thread_list_page.item_by_id(thread.id).click

      expect(thread_page).to have_no_unread_list_indicator

      thread_page.back

      expect(thread_list_page).to have_loaded
      expect(thread_list_page).to have_no_unread_item(thread.id)

      Fabricate(:chat_message, thread: thread, use_service: true)
      expect(thread_list_page).to have_unread_item(thread.id)

      thread.membership_for(current_user).update!(
        last_read_message_id: thread.reload.last_message_id,
        notification_level: :watching,
      )
      chat_page.visit_channel(channel)
      channel_page.open_thread_list

      expect(thread_list_page).to have_no_unread_item(thread.id)
      expect(thread_list_page).to have_no_unread_item(thread.id, urgent: true)
      Fabricate(:chat_message, thread: thread, use_service: true)
      expect(thread_list_page).to have_unread_item(thread.id, urgent: true)
    end

    it "does not change the unread indicator for the header icon when the user is not a member of the thread" do
      thread.remove(current_user)
      chat_page.visit_channel(channel)
      expect(channel_page).to have_no_unread_thread_indicator
      Fabricate(:chat_message, thread: thread, use_service: true)
      expect(channel_page).to have_no_unread_thread_indicator
      channel_page.open_thread_list
      expect(thread_list_page).to have_no_unread_item(thread.id)
    end

    it "allows changing tracking level for existing and unreplied threads" do
      chat_page.visit_thread(thread)
      thread_page.notification_level = :normal
      expect(thread_page).to have_notification_level("normal")

      new_thread =
        chat_thread_with_replies(
          channel: channel,
          original_message_user: other_user,
          reply_users: [other_user],
          track_replies: true,
        )
      channel.update_last_message_id!
      chat_page.visit_thread(new_thread)
      thread_page.notification_level = :tracking

      expect(thread_page).to have_notification_level("tracking")
    end

    describe "sidebar unread indicators" do
      fab!(:other_channel, :chat_channel)

      before do
        other_channel.add(current_user)
        SiteSetting.navigation_menu = "sidebar"
      end

      it "updates the channel sidebar unread indicator across visits and new thread messages" do
        chat_page.visit_channel(other_channel)
        expect(sidebar_page).to have_unread_channel(channel)

        chat_page.visit_channel(channel)
        channel_threads_page.close

        expect(sidebar_page).to have_no_unread_channel(channel)
        expect(channel_page).to have_unread_thread_indicator(count: 1)

        sidebar_page.open_channel(other_channel)
        expect(page).to have_current_path(other_channel.relative_url)
        expect(chat_page).to have_finished_loading
        expect(sidebar_page).to have_no_unread_channel(channel)

        Fabricate(:chat_message, thread: thread, use_service: true)
        expect(sidebar_page).to have_unread_channel(channel)

        chat_page.visit_channel(channel)
        expect(sidebar_page).to have_no_unread_channel(channel)

        Fabricate(:chat_message, thread: thread, use_service: true)
        wait_for_message_bus_catch_up
        expect(sidebar_page).to have_no_unread_channel(channel)
      end

      it "does not show an unread indicator for the channel if the user has visited the channel since the unread thread message arrived" do
        channel.membership_for(current_user).update!(last_viewed_at: Time.zone.now)
        chat_page.visit_channel(other_channel)
        expect(sidebar_page).to have_no_unread_channel(channel)
      end
    end

    context "when the user's notification level for the thread is set to normal" do
      before { thread.membership_for(current_user).update!(notification_level: :normal) }

      it "shows no unread indicator on the thread list button or in the list" do
        chat_page.visit_channel(channel)
        expect(channel_page).to have_no_unread_thread_indicator

        channel_page.open_thread_list
        expect(thread_list_page).to have_no_unread_item(thread.id)
      end
    end
  end
end
