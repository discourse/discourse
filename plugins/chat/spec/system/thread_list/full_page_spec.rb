# frozen_string_literal: true

describe "Thread list in side panel | full page" do
  fab!(:current_user, :user)
  fab!(:channel) { Fabricate(:chat_channel, threading_enabled: true) }
  fab!(:other_user, :user)

  let(:side_panel_page) { PageObjects::Pages::ChatSidePanel.new }
  let(:chat_page) { PageObjects::Pages::Chat.new }
  let(:channel_page) { PageObjects::Pages::ChatChannel.new }
  let(:side_panel) { PageObjects::Pages::ChatSidePanel.new }
  let(:thread_page) { PageObjects::Pages::ChatThread.new }
  let(:thread_list_page) { PageObjects::Components::Chat::ThreadList.new }
  let(:cdp) { PageObjects::CDP.new }

  before do
    chat_system_bootstrap(current_user, [channel])
    sign_in(current_user)
  end

  context "when there are no threads with replies" do
    it "shows an empty message and does not list threads with no replies" do
      thread = Fabricate(:chat_thread, channel: channel, original_message_user: other_user)
      channel.add(other_user).mark_read!(thread.original_message_id)
      channel.update_last_message_id!

      chat_page.visit_channel(channel)
      channel_page.open_thread_list

      expect(thread_list_page).to have_no_thread(thread)
      expect(page).to have_content(I18n.t("js.chat.threads.none"))
    end
  end

  context "for threads the user is not a participant in" do
    fab!(:thread_om) do
      message = Fabricate(:chat_message, chat_channel: channel, user: other_user)
      channel.add(other_user).mark_read!(message.id)
      channel.update_last_message_id!
      message
    end
    fab!(:new_thread_om) do
      message = Fabricate(:chat_message, chat_channel: channel, user: other_user)
      channel.add(other_user).mark_read!(message.id)
      channel.update_last_message_id!
      message
    end

    before { chat_system_user_bootstrap(user: other_user, channel: channel) }

    it "shows untracked threads and does not double up a newly created thread" do
      thread_1 =
        chat_thread_with_replies(
          channel: channel,
          original_message: thread_om,
          reply_users: [other_user],
          track_replies: true,
        )
      chat_page.visit_channel(channel)
      channel_page.open_thread_list

      expect(thread_list_page).to have_thread(thread_1)

      channel_page.reply_to(new_thread_om)
      thread_page.send_message

      expect(channel_page).to have_thread_indicator(new_thread_om)

      thread_page.close
      channel_page.open_thread_list

      expect(page).to have_css(
        thread_list_page.item_by_id_selector(new_thread_om.reload.thread_id),
        count: 1,
      )
    end
  end

  context "when there are threads that the user is participating in" do
    fab!(:thread_1) do
      thread =
        chat_thread_with_replies(
          channel: channel,
          original_message_user: other_user,
          reply_users: [current_user],
        )
      original_message = thread.original_message
      original_message.update!(excerpt: original_message.build_excerpt)
      channel.add(other_user).mark_read!(original_message.id)
      thread.add(current_user).mark_read!(thread.last_message_id)
      channel.update_last_message_id!
      thread
    end

    it "shows title with emoji, last reply date, untitled excerpt, participants, and opens the selected thread" do
      titled_thread =
        chat_thread_with_replies(
          channel: channel,
          original_message_user: other_user,
          reply_users: [current_user],
        )
      titled_thread.update!(title: "What is for dinner? :hamburger:")
      freeze_time(1.minute.from_now)
      last_reply =
        Fabricate(:chat_message, chat_channel: channel, thread: titled_thread, user: other_user)
      titled_thread.membership_for(other_user).mark_read!(last_reply.id)
      titled_thread.add(current_user).mark_read!(last_reply.id)
      titled_thread.update!(replies_count: 2)
      titled_thread.update_last_message_id!

      older_original =
        Fabricate(
          :chat_message,
          chat_channel: channel,
          user: other_user,
          created_at: thread_1.original_message.created_at - 2.minutes,
        )
      older_thread = Fabricate(:chat_thread, original_message: older_original)
      older_reply =
        Fabricate(
          :chat_message,
          chat_channel: channel,
          thread: older_thread,
          user: current_user,
          created_at: older_original.created_at + 1.minute,
        )
      older_thread.add(current_user).mark_read!(older_reply.id)
      older_thread.update!(replies_count: 1)
      older_thread.update_last_message_id!

      chat_page.visit_threads_list(channel)

      expect(thread_list_page).to have_threads(count: 3)

      titled_item = thread_list_page.item_by_id(titled_thread.id)
      expect(titled_item).to have_content("What is for dinner?")
      expect(titled_item).to have_css("img.emoji[alt='hamburger']")
      expect(titled_item).to have_css(thread_list_page.last_reply_datetime_selector(last_reply))

      thread_item = thread_list_page.item_by_id(thread_1.id)
      expect(thread_item).to have_content(thread_1.original_message.excerpt)
      expect(thread_item).to have_no_css(
        thread_list_page.avatar_selector(thread_1.original_message.user),
      )
      expect(thread_item).to have_css(".avatar[title='#{current_user.username}']")
      expect(thread_item).to have_css(".avatar[title='#{other_user.username}']")

      selected_item = thread_list_page.item_by_id(older_thread.id)
      expect(selected_item).to match_css(":nth-child(3)")
      selected_item.click

      expect(side_panel).to have_open_thread(older_thread)
    end

    it "shows an excerpt of the original message and builds one when missing", inline: true do
      update_message!(
        thread_1.original_message,
        user: thread_1.original_message.user,
        text: "This is a long message for the excerpt",
      )

      missing_excerpt_thread =
        chat_thread_with_replies(
          channel: channel,
          original_message_user: other_user,
          reply_users: [current_user],
        )
      missing_excerpt_thread.original_message.update!(excerpt: nil)
      missing_excerpt_thread.add(current_user).mark_read!(missing_excerpt_thread.last_message_id)

      chat_page.visit_threads_list(channel)

      expect(thread_list_page.item_by_id(thread_1.id)).to have_content(
        "This is a long message for the excerpt",
      )
      expect(thread_list_page.item_by_id(missing_excerpt_thread.id)).to have_content(
        missing_excerpt_thread.original_message.build_excerpt,
      )
    end

    describe "deleting and restoring the original message of the thread" do
      it "hides the thread when deleted and shows it when restored" do
        trash_message!(thread_1.original_message, user: other_user)
        chat_page.visit_threads_list(channel)

        expect(thread_list_page).to have_loaded
        expect(thread_list_page).to have_no_thread(thread_1)

        restore_message!(thread_1.original_message, user: other_user)

        expect(thread_list_page).to have_thread(thread_1)

        trash_message!(thread_1.original_message, user: other_user)

        expect(thread_list_page).to have_no_thread(thread_1)
      end
    end

    describe "updating the title of the thread" do
      let(:new_title) { "wow new title" }

      it "allows updating when user is admin" do
        current_user.update!(admin: true)
        chat_page.visit_threads_list(channel)
        thread_list_page.item_by_id(thread_1.id).click
        thread_page.header.open_settings
        find(".chat-modal-thread-settings__title-input").fill_in(with: new_title)
        find(".d-modal__footer .btn-primary").click

        expect(thread_page.header).to have_title_content(new_title)
      end

      it "allows updating only when user is the original message author" do
        thread_1.update!(original_message_user: other_user)
        thread_1.original_message.update!(user: other_user)
        chat_page.visit_threads_list(channel)
        thread_list_page.item_by_id(thread_1.id).click

        expect(thread_page.header).to have_no_settings_button

        thread_1.update!(original_message_user: current_user)
        thread_1.original_message.update!(user: current_user)
        chat_page.visit_threads_list(channel)
        thread_list_page.item_by_id(thread_1.id).click
        thread_page.header.open_settings
        find(".chat-modal-thread-settings__title-input").fill_in(with: new_title)
        find(".d-modal__footer .btn-primary").click

        expect(thread_page.header).to have_title_content(new_title)
      end
    end
  end
end
