# frozen_string_literal: true

RSpec.describe "Chat | composer | channel" do
  fab!(:channel_1, :chat_channel)
  fab!(:message_1) { Fabricate(:chat_message, chat_channel: channel_1) }
  fab!(:current_user, :admin)

  let(:chat_page) { PageObjects::Pages::Chat.new }
  let(:channel_page) { PageObjects::Pages::ChatChannel.new }
  let(:thread_page) { PageObjects::Pages::ChatThread.new }
  let(:cdp) { PageObjects::CDP.new }

  before do
    chat_system_bootstrap
    channel_1.add(current_user)
    sign_in(current_user)
  end

  describe "reply to message" do
    context "when raw contains html" do
      fab!(:message_1) do
        Fabricate(:chat_message, chat_channel: channel_1, message: "<abbr>abbr</abbr>")
      end

      before do
        channel_1.update_last_message_id!
        channel_1.add(message_1.user).update!(last_read_message: message_1)
      end

      it "renders text in the details" do
        chat_page.visit_channel(channel_1)

        channel_page.reply_to(message_1)

        expect(channel_page.composer.message_details).to have_message(
          id: message_1.id,
          exact_text: "<abbr>abbr</abbr>",
        )
      end
    end

    context "when threading is disabled" do
      it "replies to the message" do
        chat_page.visit_channel(channel_1)
        channel_page.reply_to(message_1)

        expect(channel_page.composer.message_details).to be_replying_to(message_1)
      end
    end

    context "when threading is enabled" do
      before { channel_1.update!(threading_enabled: true) }

      it "replies in the thread" do
        chat_page.visit_channel(channel_1)
        channel_page.reply_to(message_1)

        expect(thread_page.composer).to be_focused

        screenshot_marker(label: "chat-thread", only: "desktop")
      end
    end
  end

  describe "edit message" do
    fab!(:message_1) { Fabricate(:chat_message, chat_channel: channel_1, user: current_user) }

    it "cancels edits with Escape or close and applies submitted edits offline" do
      # The composer can be ready before the browser finishes loading web fonts.
      page.driver.with_playwright_page do |browser_page|
        browser_page.goto(channel_1.url, waitUntil: "commit")
      end
      expect(page).to have_css(
        ".chat-channel.--loaded[data-id='#{channel_1.id}'] .chat-composer.is-enabled",
      )

      channel_page.edit_message(message_1)

      expect(channel_page.composer).to be_editing_message(message_1)

      channel_page.composer.cancel_shortcut

      expect(channel_page.composer).to be_editing_no_message

      channel_page.edit_message(message_1)
      expect(channel_page.composer).to be_editing_message(message_1)
      channel_page.composer.cancel_editing

      expect(channel_page.composer).to be_editing_no_message

      cdp.with_network_disconnected do
        channel_page.edit_message(message_1, "instant")

        expect(channel_page.messages).to have_message(
          text: message_1.message + " instant",
          persisted: false,
        )
      end
    end
  end

  context "when click on reply indicator" do
    fab!(:intervening_message) { Fabricate(:chat_message, chat_channel: channel_1) }
    fab!(:reply) { Fabricate(:chat_message, chat_channel: channel_1, in_reply_to: message_1) }

    it "highlights the message" do
      chat_page.visit_channel(channel_1)

      within(channel_page.message_by_id(reply.id)) { find(".chat-reply").click }

      expect(channel_page.messages).to have_message(id: message_1.id, highlighted: true)
    end
  end

  describe "emoji autocomplete" do
    it "dismisses autocomplete on whitespace and preserves the draft when picking an emoji" do
      incomplete_emoji_term = ":gri"
      chat_page.visit_channel(channel_1)

      channel_page.composer.input.send_keys(incomplete_emoji_term)
      expect(page).to have_css(".autocomplete.ac-emoji .emoji-shortname", text: "grimacing")

      channel_page.composer.input.send_keys(" ")
      expect(page).to have_no_css(".autocomplete.ac-emoji")

      channel_page.composer.fill_in(with: "")
      channel_page.composer.input.send_keys("Hello #{incomplete_emoji_term}")

      expect(page).to have_css(".autocomplete.ac-emoji")
      find(".autocomplete.ac-emoji ul li", text: "more").click
      expect(page).to have_css(".emoji-picker")

      emoji_element = find(".emoji-picker .emoji[data-emoji]", match: :first)
      emoji_element.click

      actual_value = channel_page.composer.value

      expect(actual_value).to start_with("Hello "),
      "Expected message to preserve 'Hello' but got: '#{actual_value}'"

      expect(actual_value).not_to end_with(incomplete_emoji_term),
      "Expected incomplete emoji term to be replaced with emoji but got: '#{actual_value}'"

      expect(actual_value).to match(/Hello :\w+: $/),
      "Expected format 'Hello :emoji_name: ' but got: '#{actual_value}'"
    end
  end
end
