# frozen_string_literal: true

RSpec.describe "Chat channel" do
  fab!(:current_user, :user)
  fab!(:channel_1, :chat_channel)
  fab!(:message_1) { Fabricate(:chat_message, use_service: true, chat_channel: channel_1) }

  let(:chat_page) { PageObjects::Pages::Chat.new }
  let(:channel_page) { PageObjects::Pages::ChatChannel.new }
  let(:sidebar_page) { PageObjects::Pages::ChatSidebar.new }
  let(:side_panel_page) { PageObjects::Pages::ChatSidePanel.new }

  before do
    chat_system_bootstrap(current_user)
    channel_1.add(current_user)
    sign_in(current_user)
  end

  context "when has unread threads" do
    fab!(:thread_1) { Fabricate(:chat_thread, channel: channel_1) }

    before do
      channel_1.update!(threading_enabled: true)
      thread_1.update_last_message_id!
      channel_1.update_last_message_id!
      thread_1.add(current_user)
      Fabricate(:chat_message, thread: thread_1, use_service: true)
    end

    context "when visiting channel" do
      it "opens thread panel" do
        chat_page.visit_channel(channel_1)

        expect(side_panel_page).to have_open_thread_list
      end
    end

    context "when visiting channel on mobile", mobile: true do
      it "doesn’t open  thread panel" do
        chat_page.visit_channel(channel_1)

        expect(side_panel_page).to have_no_open_thread_list
      end
    end

    context "when visiting thread" do
      it "doesn’t open thread panel" do
        chat_page.visit_thread(thread_1)

        expect(side_panel_page).to have_no_open_thread_list
      end
    end

    context "when opening channel message" do
      it "doesn’t open  thread panel" do
        chat_page.visit_channel(channel_1, message_id: message_1.id)

        expect(side_panel_page).to have_no_open_thread_list
      end
    end
  end

  context "when first batch of messages doesn't fill page" do
    fab!(:recent_messages) do
      Fabricate.times(
        Chat::MessagesQuery::PAST_MESSAGE_LIMIT + 1,
        :chat_message,
        user: current_user,
        chat_channel: channel_1,
      )
    end

    it "autofills for older messages without scrolling" do
      newest_message = recent_messages.last
      channel_1.update_last_message_id!
      channel_1.membership_for(current_user).update!(last_read_message: newest_message)

      chat_page.prefers_full_page
      visit("/")
      # cheap trick to ensure the messages don't fill the initial page
      page.execute_script(
        "document.head.insertAdjacentHTML('beforeend', `<style>.chat-message-text{font-size:3px;}</style>`)",
      )
      PageObjects::CDP
        .new
        .with_paused_request(
          %r{/channels/#{channel_1.id}/messages\?.*direction=past},
        ) do |older_page|
          sidebar_page.open_channel(channel_1)

          older_page.wait
          expect(channel_page.messages).to have_message(id: newest_message.id)
          expect(channel_page.messages).to have_no_message(id: message_1.id)
          older_page.resume
        end

      expect(channel_page.messages).to have_message(id: message_1.id)
    end
  end

  context "when sending a message" do
    context "with two sessions opened on same channel" do
      it "syncs the messages" do
        Jobs.run_immediately!

        sign_in(current_user)
        chat_page.visit_channel(channel_1)

        original_window = current_window
        new_tab = open_new_window(:tab)

        within_window new_tab do
          chat_page.visit_channel(channel_1)
        end

        within_window original_window do
          channel_page.send_message("test_message")
        end

        within_window(new_tab) do
          expect(channel_page.messages).to have_message(text: "test_message")
        end
      end
    end

    it "allows to edit this message once persisted" do
      chat_page.visit_channel(channel_1)
      channel_page.send_message("aaaaaa")

      expect(channel_page.messages).to have_message(persisted: true, text: "aaaaaa")

      last_message = find(".chat-message-container:last-child")
      last_message.hover

      expect(channel_page).to have_css(
        ".chat-message-actions-container[data-id='#{last_message["data-id"]}']",
      )
    end
  end

  context "with more than one page of message history" do
    fab!(:history) do
      authors = Fabricate.times(2, :user)
      Array.new(50) do |index|
        # Keep adjacent messages ungrouped so the history fills the scroller.
        Fabricate(:chat_message, chat_channel: channel_1, user: authors[index % authors.size])
      end
    end

    before { channel_1.update_last_message_id! }

    it "loads the most recent messages after sending a message" do
      unloaded_message = Fabricate(:chat_message, chat_channel: channel_1)
      channel_1.update!(last_message: unloaded_message)
      chat_page.visit_channel(channel_1, message_id: message_1.id)
      expect(channel_page.messages).to have_no_message(id: unloaded_message.id)

      channel_page.send_message
      expect(channel_page.messages).to have_message(id: unloaded_message.id)
    end

    it "jumps to the bottom of the channel when clicking the arrow" do
      unloaded_message = Fabricate(:chat_message, chat_channel: channel_1)
      channel_1.update!(last_message: unloaded_message)
      visit("/chat/c/-/#{channel_1.id}/#{message_1.id}")

      expect(channel_page).to have_no_loading_skeleton
      expect(page).to have_no_css("[data-id='#{unloaded_message.id}']")

      find(".chat-channel:not(.loading) .chat-scroll-to-bottom__button.visible").click

      expect(channel_page).to have_no_loading_skeleton
      expect(page).to have_css("[data-id='#{unloaded_message.id}']")
      expect(page).to have_css(".-last-read[data-id='#{unloaded_message.id}']")
    end

    it "scrolls to the correct last read message" do
      channel_1.membership_for(current_user).update!(last_read_message: message_1)
      chat_page.visit_channel(channel_1)

      expect(page).to have_css("[data-id='#{history.first.id}']")
      expect(page).to have_no_css("[data-id='#{history.last.id}']")
    end

    it "doesn’t scroll and keeps the scroll-to-bottom arrow when not at bottom" do
      visit("/chat/c/-/#{channel_1.id}/#{message_1.id}")

      expect(page).to have_css(".chat-scroll-to-bottom__button.visible")

      new_message = Fabricate(:chat_message, chat_channel: channel_1, use_service: true)

      expect(channel_page.messages).to have_message(id: new_message.id)
      expect(page).to have_css(".chat-scroll-to-bottom__button.visible")
    end

    it "resets the active message when scrolling" do
      chat_page.visit_channel(channel_1)
      last_message = find(".chat-message-container:last-child")
      last_message.hover
      actions = ".chat-message-actions-container[data-id='#{last_message["data-id"]}']"
      expect(page).to have_css(actions)

      find(".chat-messages-scroller").scroll_to(0, -1000)
      expect(page).to have_no_css(actions)
    end
  end

  context "when a message contains mentions" do
    fab!(:other_user, :user)
    fab!(:message) do
      Fabricate(
        :chat_message,
        chat_channel: channel_1,
        message:
          "hello @here @all @#{current_user.username} @#{other_user.username} @unexisting @system",
        user: other_user,
      )
    end

    before do
      SiteSetting.enable_user_status = true
      current_user.set_status!("off to dentist", "tooth")
      other_user.set_status!("surfing", "man_surfing")
      channel_1.add(other_user)
    end

    it "highlights mentions and shows the mentioned users’ statuses" do
      Fabricate(:user_chat_mention, user: current_user, chat_message: message)
      Fabricate(:user_chat_mention, user: other_user, chat_message: message)
      chat_page.visit_channel(channel_1)

      expect(page).to have_selector(".mention.--wide", text: "@here")
      expect(page).to have_selector(".mention.--wide", text: "@all")
      expect(page).to have_selector(".mention", text: "@#{current_user.username}")
      expect(page).to have_selector(".mention", text: "@#{other_user.username}")
      expect(page).to have_selector(".mention", text: "@unexisting")
      expect(page).to have_selector(".mention.--bot", text: "@system")
      expect(page).to have_selector(
        ".mention .user-status-message img[alt='#{current_user.user_status.emoji}']",
      )
      expect(page).to have_selector(
        ".mention .user-status-message img[alt='#{other_user.user_status.emoji}']",
      )
    end

    it "renders user status when expanding collapsed message" do
      message_1 =
        Fabricate(
          :chat_message,
          chat_channel: channel_1,
          message: "hello @#{other_user.username}",
          user: current_user,
        )
      chat_page.visit_channel(channel_1)

      channel_page.messages.delete(message_1)
      channel_page.messages.restore(message_1)

      expect(page).to have_selector(
        ".chat-message-container[data-id=\"#{message_1.id}\"] .mention .user-status-message img[alt='#{other_user.user_status.emoji}']",
      )

      other_user.set_status!("hello", "heart")

      expect(page).to have_selector(
        ".chat-message-container[data-id=\"#{message_1.id}\"] .mention .user-status-message img[alt='#{other_user.user_status.emoji}']",
      )
    end
  end

  context "when reply is right under" do
    fab!(:other_user, :user)

    before do
      Fabricate(:chat_message, in_reply_to: message_1, user: other_user, chat_channel: channel_1)
      channel_1.add(other_user)
    end

    it "doesn’t show the reply-to line" do
      chat_page.visit_channel(channel_1)

      expect(page).to have_no_selector(".chat-reply__excerpt")
    end
  end

  context "when reply is not directly connected" do
    fab!(:other_user, :user)
    fab!(:intervening_message) do
      Fabricate(:chat_message, user: other_user, chat_channel: channel_1)
    end
    fab!(:reply) do
      Fabricate(:chat_message, in_reply_to: message_1, user: other_user, chat_channel: channel_1)
    end

    before do
      channel_1.update!(last_message: reply)
      channel_1.add(other_user).update!(last_read_message: reply)
    end

    it "shows the reply-to line" do
      chat_page.visit_channel(channel_1)

      expect(page).to have_selector(".chat-reply__excerpt")
    end
  end

  context "when replying to message that has HTML tags" do
    fab!(:other_user, :user)
    fab!(:message_2) do
      Fabricate(
        :chat_message,
        user: other_user,
        chat_channel: channel_1,
        use_service: true,
        message: "<abbr>not abbr</abbr>",
      )
    end

    before do
      Fabricate(:chat_message, user: other_user, chat_channel: channel_1)
      Fabricate(:chat_message, in_reply_to: message_2, user: current_user, chat_channel: channel_1)
      channel_1.add(other_user)

      stub_request(:get, "https://foo.com/").with(headers: { "Accept" => "*/*" }).to_return(
        status: 200,
        body: "",
        headers: {
        },
      )

      stub_request(:head, "https://foo.com/").with(headers: { "Host" => "foo.com" }).to_return(
        status: 200,
        body: "",
        headers: {
        },
      )
    end

    it "renders text in the reply-to" do
      chat_page.visit_channel(channel_1)

      expect(find(".chat-reply .chat-reply__excerpt")["innerHTML"].strip).to eq(
        "&lt;abbr&gt;not abbr&lt;/abbr&gt;",
      )
    end

    it "renders escaped HTML when including a #" do
      update_message!(message_2, user: other_user, text: "#general <abbr>not abbr</abbr>")
      chat_page.visit_channel(channel_1)

      expect(find(".chat-reply .chat-reply__excerpt")["innerHTML"].strip).to eq(
        "#general &lt;abbr&gt;not abbr&lt;/abbr&gt;",
      )
    end

    it "limits excerpt length" do
      update_message!(message_2, user: other_user, text: ("a" * 160))
      chat_page.visit_channel(channel_1)

      expect(find(".chat-reply .chat-reply__excerpt")["innerHTML"].strip).to eq("a" * 150 + "…")
    end

    it "renders urls correclty in excerpts" do
      update_message!(message_2, user: other_user, text: "https://foo.com")
      chat_page.visit_channel(channel_1)

      expect(find(".chat-reply .chat-reply__excerpt")["innerHTML"].strip).to eq("https://foo.com")
    end

    it "renders safe HTML like mentions (which are just links) in the reply-to" do
      update_message!(
        message_2,
        user: other_user,
        text: "@#{other_user.username} <abbr>not abbr</abbr>",
      )
      chat_page.visit_channel(channel_1)

      expect(find(".chat-reply .chat-reply__excerpt")["innerHTML"].strip).to eq(
        "@#{other_user.username} &lt;abbr&gt;not abbr&lt;/abbr&gt;",
      )
    end
  end

  context "when messages are separated by a day" do
    before { Fabricate(:chat_message, chat_channel: channel_1, created_at: 2.days.ago) }

    it "shows a date separator" do
      chat_page.visit_channel(channel_1)

      expect(page).to have_selector(".chat-message-separator__text", text: "Today")
    end
  end

  context "when a message contains code fence" do
    fab!(:message_2) { Fabricate(:chat_message, chat_channel: channel_1, message: <<~MESSAGE) }
      Here's a message with code highlighting

      \`\`\`ruby
      Widget.triangulate(arg: "test")
      \`\`\`
      MESSAGE

    it "adds the correct lang" do
      chat_page.visit_channel(channel_1)

      expect(page).to have_selector("code.lang-ruby")
    end
  end

  context "when opening message secondary options" do
    it "doesn’t hide dropdown on mouseleave" do
      chat_page.visit_channel(channel_1)
      last_message = find(".chat-message-container:last-child")
      last_message.hover

      expect(page).to have_css(
        ".chat-message-actions-container[data-id='#{last_message["data-id"]}']",
      )

      find(".chat-message-actions-container .secondary-actions").click
      expect(page).to have_css(
        ".chat-message-actions-container .secondary-actions .select-kit-body",
      )

      PageObjects::Components::Logo.new.hover
      expect(page).to have_css(
        ".chat-message-actions-container .secondary-actions .select-kit-body",
      )

      find("#site-logo").click
      expect(page).to have_no_css(
        ".chat-message-actions-container .secondary-actions .select-kit-body",
      )
    end
  end

  it "renders emojis in page title" do
    channel_1.update!(name: ":dog: Dogs")
    chat_page.visit_channel(channel_1)

    expect(page).to have_title("#🐕 Dogs - Chat - Discourse")
  end

  context "when messages are sent with client timestamps" do
    it "orders messages by client timestamp rather than server timestamp" do
      first_message =
        Chat::CreateMessage.call(
          params: {
            chat_channel_id: channel_1.id,
            message: "I was created first but should appear second",
            client_created_at: 30.seconds.ago.iso8601,
          },
          guardian: current_user.guardian,
        ).message_instance

      second_message =
        Chat::CreateMessage.call(
          params: {
            chat_channel_id: channel_1.id,
            message: "I was created second but should appear first",
            client_created_at: 45.seconds.ago.iso8601,
          },
          guardian: current_user.guardian,
        ).message_instance

      chat_page.visit_channel(channel_1)

      expect(page).to have_selector(
        ".chat-message-container[data-id='#{first_message.id}'] .chat-message-text",
        text: "I was created first but should appear second",
      )
      expect(page).to have_selector(
        ".chat-message-container[data-id='#{second_message.id}'] .chat-message-text",
        text: "I was created second but should appear first",
      )

      messages = page.all(".chat-message-container[data-id]")
      message_ids = messages.map { |msg| msg["data-id"].to_i }
      second_message_index = message_ids.index(second_message.id)
      first_message_index = message_ids.index(first_message.id)

      expect(second_message_index).to be < first_message_index
    end
  end
end
