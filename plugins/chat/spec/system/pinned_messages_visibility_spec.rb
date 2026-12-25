# frozen_string_literal: true

RSpec.describe "Chat pinned messages - visibility and panel management" do
  fab!(:admin)
  fab!(:channel, :chat_channel)
  fab!(:message) { Fabricate(:chat_message, chat_channel: channel, message: "Important message") }

  let(:chat_page) { PageObjects::Pages::Chat.new }
  let(:channel_page) { PageObjects::Pages::ChatChannel.new }

  # the bar only offers the list icon (and with it the unread dot) at 2+ pins
  def pin_another_message(user: admin)
    second = Fabricate(:chat_message, chat_channel: channel, message: "Second message")
    Chat::PinnedMessage.create!(chat_message: second, chat_channel: channel, user: user)
    second
  end

  before do
    chat_system_bootstrap
    channel.add(admin)
    sign_in(admin)
  end

  # dismissals live in local storage, which outlives a Capybara session reset,
  # and `fab!` hands every example the same channel id to key them by
  after do
    page.execute_script("window.localStorage.clear()") if page.current_url.start_with?("http")
  end

  it "lets a user without pin permissions hide the bar from the pins panel" do
    user = Fabricate(:user)
    channel.add(user)
    other_message = Fabricate(:chat_message, chat_channel: channel, message: "Second message")
    Chat::PinnedMessage.create!(chat_message: message, chat_channel: channel, user: admin)
    Chat::PinnedMessage.create!(chat_message: other_message, chat_channel: channel, user: admin)

    sign_in(user)
    chat_page.visit_channel(channel)
    expect(page).to have_css(".chat-pinned-bar")

    find(".chat-pinned-bar__see-all").click
    expect(page).to have_css(".chat-pinned-message", text: "Important message")
    expect(page).to have_no_css(".chat-pinned-message__unpin")

    find(".chat-pinned-messages-list__dismiss").click

    # the panel closes and the bar is dismissed (hidden) until a newer pin
    expect(page).to have_no_css(".c-routes.--channel-pins")
    expect(page).to have_no_css(".chat-pinned-bar")
  end

  it "lets a user without pin permissions dismiss a single pin from the bar and show it again" do
    user = Fabricate(:user)
    channel.add(user)
    Chat::PinnedMessage.create!(chat_message: message, chat_channel: channel, user: admin)

    sign_in(user)
    chat_page.visit_channel(channel)

    find(".chat-pinned-bar__dismiss").click
    expect(page).to have_no_css(".chat-pinned-bar")

    # the navbar button reappears as the way back to the pins panel
    find(".c-navbar__pinned-messages-btn").click
    find(".chat-pinned-messages-list__show").click

    expect(page).to have_no_css(".c-routes.--channel-pins")
    expect(page).to have_css(".chat-pinned-bar")
    expect(page).to have_no_css(".c-navbar__pinned-messages-btn")
  end

  it "lets a user who can manage pins hide the bar without unpinning" do
    Chat::PinnedMessage.create!(chat_message: message, chat_channel: channel, user: admin)

    chat_page.visit_channel(channel)
    find(".chat-pinned-bar__dismiss").click

    expect(page).to have_no_css(".chat-pinned-bar")
    # the message stays pinned for everyone else
    expect(channel.pinned_messages.count).to eq(1)

    find(".c-navbar__pinned-messages-btn").click
    find(".chat-pinned-messages-list__show").click

    expect(page).to have_css(".chat-pinned-bar")
    expect(page).to have_no_css(".c-navbar__pinned-messages-btn")
  end

  it "toggles the pins panel from the bar and hides the bar without unpinning" do
    Chat::PinnedMessage.create!(chat_message: message, chat_channel: channel, user: admin)
    pin_another_message

    chat_page.visit_channel(channel)

    find(".chat-pinned-bar__see-all").click
    expect(page).to have_css(".c-routes.--channel-pins")

    # clicking again closes the panel
    find(".chat-pinned-bar__see-all").click
    expect(page).to have_no_css(".c-routes.--channel-pins")

    find(".chat-pinned-bar__see-all").click
    expect(page).to have_css(".c-routes.--channel-pins")
    find(".chat-pinned-messages-list__dismiss").click

    expect(page).to have_no_css(".c-routes.--channel-pins")
    expect(page).to have_no_css(".chat-pinned-bar")
    expect(channel.pinned_messages.count).to eq(2)
  end

  context "when unpinning from the pinned messages panel" do
    fab!(:pin) do
      Fabricate(:chat_pinned_message, chat_message: message, chat_channel: channel, user: admin)
    end
    fab!(:second_message) do
      Fabricate(:chat_message, chat_channel: channel, message: "Second message")
    end
    fab!(:second_pin) do
      Fabricate(
        :chat_pinned_message,
        chat_message: second_message,
        chat_channel: channel,
        user: admin,
      )
    end

    it "lets a pin manager unpin a message from the panel" do
      chat_page.visit_channel(channel)
      find(".chat-pinned-bar__see-all").click
      expect(page).to have_css(".c-routes.--channel-pins")

      row = find(".chat-pinned-message", text: "Important message")
      row.hover
      expect(row).to have_css(
        ".chat-pinned-message__unpin[aria-label='#{I18n.t("js.chat.unpin_message")}']",
      )
      row.find(".chat-pinned-message__unpin").click

      expect(page).to have_css(
        "#a11y-announcements-polite",
        text: I18n.t("js.chat.pinned_messages.message_unpinned"),
        visible: :all,
      )

      expect(page).to have_no_css(".chat-pinned-message", text: "Important message")
      expect(page).to have_css(".chat-pinned-message", text: "Second message")

      # focus moves to the next row instead of falling back to <body>
      expect(page).to have_css(".chat-pinned-message__unpin:focus")

      find(".c-navbar__close-pins-button").click

      expect(channel_page.message_by_id(message.id)).to have_no_css(".chat-message-info__pinned")

      # the remaining pin still counts: the bar must not vanish
      expect(page).to have_css(".chat-pinned-bar__excerpt", text: "Second message")
    end

    it "lets a pin manager unpin a message on mobile", mobile: true do
      chat_page.visit_channel(channel)
      find(".chat-pinned-bar__see-all").click
      expect(page).to have_css(".c-routes.--channel-pins")

      find(".chat-pinned-message", text: "Important message").find(
        ".chat-pinned-message__unpin",
      ).click

      expect(page).to have_css(".chat-pinned-message", text: "Second message")
      expect(page).to have_no_css(".chat-pinned-message", text: "Important message")
    end
  end

  context "when viewing pinned messages attribution" do
    it "shows 'Pinned by you' when current user pinned the message" do
      pin_another_message

      chat_page.visit_channel(channel)
      channel_page.messages.find(id: message.id).secondary_action("pin")

      expect(page).to have_css(".chat-message-info__pinned")
      find(".chat-pinned-bar__see-all").click

      expect(page).to have_css(".c-routes.--channel-pins")
      expect(page).to have_css(
        ".chat-pinned-message__pinned-by",
        text: I18n.t("js.chat.pinned_messages.pinned_by_you"),
      )
    end

    context "when another user pinned the message" do
      fab!(:other_user, :user)

      before do
        channel.add(other_user)
        Chat::PinnedMessage.create!(
          chat_message: message,
          chat_channel: channel,
          pinned_by_id: other_user.id,
        )
        pin_another_message(user: other_user)
      end

      it "shows 'Pinned by [username]'" do
        chat_page.visit_channel(channel)
        find(".chat-pinned-bar__see-all").click

        expect(page).to have_css(".c-routes.--channel-pins")
        expect(page).to have_css(
          ".chat-pinned-message__pinned-by",
          text: I18n.t("js.chat.pinned_messages.pinned_by_user", username: other_user.username),
        )
      end
    end
  end
end
