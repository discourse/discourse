# frozen_string_literal: true

RSpec.describe "Quoting chat message transcripts" do
  with_select_controls(false)

  fab!(:current_user, :user)
  fab!(:admin)
  fab!(:chat_channel_1, :chat_channel)

  let(:cdp) { PageObjects::CDP.new }
  let(:chat_page) { PageObjects::Pages::Chat.new }
  let(:channel_page) { PageObjects::Pages::ChatChannel.new }
  let(:topic_page) { PageObjects::Pages::Topic.new }
  let(:thread_page) { PageObjects::Pages::ChatThread.new }
  let(:drawer_page) { PageObjects::Pages::ChatDrawer.new }

  before do
    chat_system_bootstrap(admin, [chat_channel_1])
    chat_channel_1.add(current_user)
    sign_in(current_user)
  end

  def copy_messages_to_clipboard(messages)
    messages = Array.wrap(messages)
    messages.each { |message| channel_page.messages.select(message) }
    channel_page.selection_management.copy
    toasts = PageObjects::Components::Toasts.new
    expect(toasts).to have_success(I18n.t("js.chat.quote.copy_success"))
    clipboard_text = cdp.read_clipboard
    expect(clipboard_text.chomp).to eq(generate_transcript(messages, current_user))
    toasts.close_button.click
    expect(toasts).to have_no_message
    clipboard_text
  end

  def generate_transcript(messages, acting_user)
    messages = Array.wrap(messages)
    Chat::TranscriptService
      .new(
        messages.first.chat_channel,
        acting_user,
        messages_or_ids: messages.map(&:id),
        opts: {
          expand_thread: true,
        },
      )
      .generate_markdown
      .chomp
  end

  describe "copying quote transcripts with the clipboard" do
    before { cdp.allow_clipboard }

    context "when quoting single and multiple messages into topics and chat" do
      fab!(:post_1, :post)
      fab!(:message_1) { Fabricate(:chat_message, chat_channel: chat_channel_1) }
      fab!(:message_2) { Fabricate(:chat_message, chat_channel: chat_channel_1) }

      it "quotes messages into chat and topics" do
        chat_page.visit_channel(chat_channel_1)

        single_clip = copy_messages_to_clipboard(message_1)
        channel_page.selection_management.cancel
        channel_page.send_message(single_clip)

        expect(page).to have_css(".chat-message", count: 3)
        expect(page).to have_css(".chat-transcript")

        multi_clip = copy_messages_to_clipboard([message_1, message_2])
        topic_page.visit_topic_and_open_composer(post_1.topic)
        topic_page.fill_in_composer("This is a new post!\n\n" + single_clip)

        within(".d-editor-preview") { expect(page).to have_css(".chat-transcript") }

        topic_page.send_reply
        selector = topic_page.post_by_number_selector(2)

        expect(page).to have_css(selector)
        within(selector) { expect(page).to have_css(".chat-transcript") }

        topic_page.click_reply_button
        topic_page.fill_in_composer("This is a new post!\n\n" + multi_clip)

        expect(page).to have_css(".d-editor-preview .chat-transcript", count: 2)
        expect(page).to have_css(
          ".d-editor-preview .chat-transcript-group__channel",
          text: chat_channel_1.name,
        )

        topic_page.send_reply

        selector = topic_page.post_by_number_selector(3)
        expect(page).to have_css("#{selector} .chat-transcript", count: 2)
      end
    end

    context "when quoting a message containing a onebox" do
      fab!(:post_1, :post)
      fab!(:message_1) { Fabricate(:chat_message, chat_channel: chat_channel_1) }

      before do
        Oneboxer.stubs(:preview).returns(
          "<aside class=\"onebox\"><article class=\"onebox-body\"><h3><a href=\"http://www.example.com/article.html\" tabindex=\"-1\">An interesting article</a></h3></article></aside>",
        )
        message_1.update!(message: "http://www.example.com/has-title.html")
        message_1.rebake!
      end

      it "pastes a transcript with the onebox content" do
        chat_page.visit_channel(chat_channel_1)

        clip_text = copy_messages_to_clipboard(message_1)
        topic_page.visit_topic_and_open_composer(post_1.topic)
        topic_page.fill_in_composer(clip_text)

        within(".chat-transcript-messages") do
          expect(page).to have_content("An interesting article")
        end
      end
    end
  end

  context "when viewing transcripts in posts" do
    fab!(:other_user, :user)
    fab!(:message_1) { Fabricate(:chat_message, chat_channel: chat_channel_1, user: current_user) }
    fab!(:message_2) { Fabricate(:chat_message, chat_channel: chat_channel_1, user: other_user) }
    fab!(:thread) do
      Fabricate(:chat_thread, channel: chat_channel_1, title: "Ideas", with_replies: 2)
    end

    let(:user_card) { PageObjects::Components::UserCard.new }

    fab!(:post_1) do
      Fabricate(:post, raw: generate_transcript([message_1, message_2], current_user))
    end
    fab!(:thread_post) do
      chat_channel_1.update!(threading_enabled: true)
      Fabricate(:post, raw: generate_transcript(thread.original_message, current_user))
    end

    it "groups multi-user messages with user card links and shows threads expanded with header" do
      topic_page.visit_topic(post_1.topic)

      within(topic_page.post_by_number_selector(1)) do
        expect(page).to have_css(".chat-transcript-group", count: 1)
        expect(page).to have_css(".chat-transcript-group__channel", text: chat_channel_1.name)
        expect(page).to have_css(".chat-transcript-group__body .chat-transcript", count: 2)
        [message_1, message_2].each do |message|
          expect(page).to have_css(
            ".chat-transcript-datetime a[href$='/chat/c/-/#{chat_channel_1.id}/#{message.id}']",
          )
        end
      end

      find(".chat-transcript[data-message-id='#{message_2.id}'] .chat-transcript-username a").click

      expect(user_card).to be_showing_user(other_user.username)
      expect(page).to have_current_path(%r{/t/[^/]+/#{post_1.topic.id}})

      topic_page.visit_topic(thread_post.topic)

      within(topic_page.post_by_number_selector(1)) do
        expect(page).to have_no_css(".chat-transcript details")
        expect(page).to have_css(
          ".chat-transcript-group__thread a[href$='/chat/c/-/#{chat_channel_1.id}/t/#{thread.id}']",
          text: "Ideas",
        )
        expect(page).to have_no_css(".chat-transcript-group__body .chat-transcript-thread-header")

        thread.replies.each do |reply|
          expect(page).to have_css(
            ".chat-transcript-datetime a[href$='/chat/c/-/#{chat_channel_1.id}/t/#{thread.id}/#{reply.id}']",
          )
        end
      end
    end
  end

  context "when quoting into a topic directly" do
    fab!(:message_1) { Fabricate(:chat_message, chat_channel: chat_channel_1) }
    let(:topic_title) { "Some topic title for testing" }

    it "opens the topic composer with correct state" do
      chat_page.visit_channel(chat_channel_1)
      channel_page.messages.select(message_1)
      channel_page.selection_management.quote

      expect(topic_page).to have_expanded_composer
      expect(topic_page).to have_composer_content(generate_transcript(message_1, current_user))
      expect(page).to have_css(
        ".category-input .select-kit-header[data-value='#{chat_channel_1.chatable.id}']",
      )
      expect(page).not_to have_current_path(chat_channel_1.chatable.url)

      topic_page.fill_in_composer_title(topic_title)
      topic_page.send_reply

      selector = topic_page.post_by_number_selector(1)
      expect(page).to have_css(selector)
      within(selector) { expect(page).to have_css(".chat-transcript") }

      topic = Topic.find_by(user: current_user, title: topic_title)
      expect(page).to have_current_path(topic.url)
    end

    context "when quoting from a thread" do
      fab!(:thread_1) { Fabricate(:chat_thread, channel: chat_channel_1) }

      before { chat_channel_1.update!(threading_enabled: true) }

      context "when in drawer mode" do
        before { chat_page.prefers_drawer }

        it "correctly quotes the message" do
          visit("/")
          chat_page.open_from_header
          drawer_page.open_channel(thread_1.channel)
          channel_page.reply_to(message_1)
          expect(drawer_page).to have_open_thread
          thread_page.messages.select(message_1)
          thread_page.selection_management.quote

          expect(topic_page).to have_composer_content(generate_transcript(message_1, current_user))
        end
      end
    end

    context "when on mobile" do
      it "first navigates to the channel's category before opening the topic composer with the quote prefilled",
         mobile: true do
        chat_page.visit_channel(chat_channel_1)
        channel_page.messages.select(message_1)
        channel_page.selection_management.quote

        expect(topic_page).to have_expanded_composer
        expect(topic_page).to have_composer_content(generate_transcript(message_1, current_user))
        expect(page).to have_current_path(chat_channel_1.chatable.url)
        expect(page).to have_css(
          ".category-input .select-kit-header[data-value='#{chat_channel_1.chatable.id}']",
        )
      end
    end
  end
end
