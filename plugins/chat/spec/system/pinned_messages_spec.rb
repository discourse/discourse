# frozen_string_literal: true

RSpec.describe "Chat pinned messages" do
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

  it "allows staff to pin a message" do
    chat_page.visit_channel(channel)

    channel_page.messages.find(id: message.id).secondary_action("pin")

    expect(page).to have_css(".chat-message-info__pinned")
    expect(page).to have_css(".chat-pinned-bar__excerpt", text: "Important message")
  end

  # separate example: unpinning while the bar is still appearing shifts the
  # scroller under the open message actions menu
  it "allows staff to unpin a message" do
    Chat::PinnedMessage.create!(chat_message: message, chat_channel: channel, user: admin)

    chat_page.visit_channel(channel)
    expect(page).to have_css(".chat-pinned-bar")

    channel_page.messages.find(id: message.id).secondary_action("unpin")

    expect(page).to have_no_css(".chat-message-info__pinned")
    expect(page).to have_no_css(".chat-pinned-bar")
  end

  it "escapes upload filenames in the pinned message bar" do
    SiteSetting.content_security_policy = false
    attacker = Fabricate(:user)
    victim = Fabricate(:user)
    upload =
      Fabricate(
        :upload,
        user: attacker,
        original_filename: %q(<svg onload="this.dataset.pinnedFilenameXss='true'"></svg>.png),
      )
    message.update!(
      user: attacker,
      message: "",
      cooked: "",
      excerpt: upload.original_filename,
      uploads: [upload],
    )
    channel.add(attacker)
    channel.add(victim)
    Chat::PinnedMessage.create!(chat_message: message, chat_channel: channel, user: admin)

    sign_in(victim)
    chat_page.visit_channel(channel)

    expect(page).to have_css(".chat-pinned-bar__excerpt")
    expect(page).to have_no_css(".chat-pinned-bar__excerpt svg[data-pinned-filename-xss='true']")
    expect(page).to have_no_css(".chat-pinned-bar__excerpt svg[onload]")
    expect(find(".chat-pinned-bar__excerpt").native.inner_html).to include("&lt;svg")
  end

  it "shows unread indicator for unseen pins" do
    pin_another_message # a self-pin is never unseen, and it brings out the list icon

    chat_page.visit_channel(channel)
    expect(page).to have_css(".chat-pinned-bar")

    # Another user pins the message while admin is viewing
    pin =
      Chat::PinnedMessage.create!(
        chat_message: message,
        chat_channel: channel,
        user: Fabricate(:admin),
      )
    Chat::Publisher.publish_pin!(channel, message, pin)

    expect(page).to have_css(".chat-pinned-bar__unread-indicator")

    find(".chat-pinned-bar__see-all").click
    expect(page).to have_css(".c-routes.--channel-pins")

    find(".c-navbar__close-pins-button").click

    expect(page).to have_css(".chat-pinned-bar__see-all")
    expect(page).to have_no_css(".chat-pinned-bar__unread-indicator")
  end

  it "marks pins as read when viewing the panel" do
    other_admin = Fabricate(:admin)
    Chat::PinnedMessage.create!(chat_message: message, chat_channel: channel, user: other_admin)
    pin_another_message(user: other_admin)

    chat_page.visit_channel(channel)
    expect(page).to have_css(".chat-pinned-bar__unread-indicator")

    find(".chat-pinned-bar__see-all").click
    expect(page).to have_css(".c-routes.--channel-pins")

    page.refresh

    # Load the channel without reopening the panel to check the persisted read state.
    chat_page.visit_channel(channel)
    expect(page).to have_css(".chat-pinned-bar")
    expect(page).to have_no_css(".chat-pinned-bar__unread-indicator")
  end

  it "shows unseen pin icon in the panel for pins not yet viewed" do
    other_user = Fabricate(:admin)
    Chat::PinnedMessage.create!(chat_message: message, chat_channel: channel, user: other_user)
    pin_another_message(user: other_user)

    chat_page.visit_channel(channel)
    find(".chat-pinned-bar__see-all").click
    expect(page).to have_css(".c-routes.--channel-pins")
    expect(page).to have_css(".chat-pinned-message__pinned-by-icon")

    find(".c-navbar__close-pins-button").click
    find(".chat-pinned-bar__see-all").click
    expect(page).to have_css(".c-routes.--channel-pins")
    expect(page).to have_css(".chat-pinned-message", count: 2)
    expect(page).to have_no_css(".chat-pinned-message__pinned-by-icon")
  end

  it "keeps the sticky bar in sync as messages are pinned and unpinned" do
    other_message = Fabricate(:chat_message, chat_channel: channel, message: "Second message")

    chat_page.visit_channel(channel)

    # Each pin change reloads the bar's pins when its MessageBus echo arrives; the
    # excerpt shows the newest pin, so it changes only once that reload has landed.
    # Waiting for it keeps the reload from shifting the list under the next hover.

    # first pin: bar appears, no position indicator for a single pin
    channel_page.messages.find(id: message.id).secondary_action("pin")
    expect(page).to have_css(".chat-pinned-bar__excerpt", text: message.message)
    expect(page).to have_no_css(".chat-pinned-bar__indicator")

    # second pin: position indicator appears with a segment per pin
    channel_page.messages.find(id: other_message.id).secondary_action("pin")
    expect(page).to have_css(".chat-pinned-bar__indicator-segment", count: 2)
    expect(page).to have_css(".chat-pinned-bar__excerpt", text: other_message.message)

    # unpin one: bar stays, back to a single pin
    channel_page.messages.find(id: other_message.id).secondary_action("unpin")
    expect(page).to have_css(".chat-pinned-bar__excerpt", text: message.message)
    expect(page).to have_no_css(".chat-pinned-bar__indicator")

    # unpin the last one: bar disappears
    channel_page.messages.find(id: message.id).secondary_action("unpin")
    expect(page).to have_no_css(".chat-pinned-bar")
  end

  it "cycles through pins in the bar and jumps to a pin from the ordered panel" do
    other_message = Fabricate(:chat_message, chat_channel: channel, message: "Second message")
    Chat::PinnedMessage.create!(chat_message: message, chat_channel: channel, user: admin)
    Chat::PinnedMessage.create!(chat_message: other_message, chat_channel: channel, user: admin)

    chat_page.visit_channel(channel)

    # newest pin is shown first
    expect(page).to have_css(".chat-pinned-bar__excerpt", text: "Second message")

    find(".chat-pinned-bar__jump").click
    expect(page).to have_css(".chat-pinned-bar__excerpt", text: "Important message")

    find(".chat-pinned-bar__jump").click
    expect(page).to have_css(".chat-pinned-bar__excerpt", text: "Second message")

    find(".chat-pinned-bar__see-all").click
    expect(page).to have_css(".chat-pinned-message:first-child", text: "Important message")
    expect(page).to have_css(".chat-pinned-message:last-child", text: "Second message")

    find(".chat-pinned-message", text: "Important message").click

    expect(page).to have_css(".chat-pinned-bar__excerpt", text: "Important message")
  end

  it "removes a pinned message from the bar when it is deleted" do
    Chat::PinnedMessage.create!(chat_message: message, chat_channel: channel, user: admin)

    chat_page.visit_channel(channel)
    expect(page).to have_css(".chat-pinned-bar")

    # deleting unpins server-side and broadcasts an unpin event
    channel_page.messages.delete(message)

    expect(page).to have_no_css(".chat-pinned-bar")
  end
end
