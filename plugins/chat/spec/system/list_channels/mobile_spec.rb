# frozen_string_literal: true

RSpec.describe "List channels | mobile", mobile: true do
  fab!(:current_user, :user)

  let(:chat) { PageObjects::Pages::Chat.new }
  let(:channels_index) { PageObjects::Components::Chat::ChannelsIndex.new }
  let(:header) { PageObjects::Components::Chat::Header.new }

  before do
    chat_system_bootstrap
    sign_in(current_user)
  end

  it "shows empty states, admin channel creation container, DM starter, and disabled states" do
    visit("/chat/channels")
    expect(page).to have_selector(".empty-state")

    visit("/chat/direct-messages")
    expect(page).to have_selector(".channels-list-container")
    find(".chat-channel-list-options-button").click
    find('[data-menu-option-id="startDm"]').click
    expect(chat.message_creator).to be_opened

    current_user.user_option.update!(chat_enabled: false)
    visit("/chat")
    expect(page).to have_css(".chat-disabled")
    expect(page).to have_no_css(".channels-list-container")

    current_user.user_option.update!(chat_enabled: true)
    SiteSetting.chat_enabled = false
    visit("/chat")
    expect(header).to have_no_chat_button
    expect(page).to have_no_css(".channels-list-container")

    SiteSetting.chat_enabled = true
    current_user.update!(admin: true)
    visit("/chat/channels")
    expect(page).to have_css(".channels-list-container")
  end

  it "lists accessible public and DM channels with previews, hiding inaccessible ones" do
    category_channel_1 = Fabricate(:category_channel)
    dm_channel_1 = Fabricate(:direct_message_channel, users: [current_user])
    inaccessible_dm_channel_1 = Fabricate(:direct_message_channel)

    visit("/chat/channels")
    expect(page).to have_css("#public-channels .empty-state")
    expect(chat).to have_no_public_channel(category_channel_1)

    category_message =
      Fabricate(:chat_message, chat_channel: category_channel_1, user: current_user)
    category_channel_1.update!(last_message: category_message, messages_count: 1)
    category_channel_1.add(current_user).mark_read!(category_message.id)

    dm_message = Fabricate(:chat_message, chat_channel: dm_channel_1, user: current_user)
    dm_channel_1.update!(last_message: dm_message, messages_count: 1)
    dm_channel_1.membership_for(current_user).mark_read!(dm_message.id)

    visit("/chat")
    find("#c-footer-direct-messages").click
    expect(page).to have_css("#direct-message-channels")
    expect(page.find(".direct-message-channels")).to have_content(current_user.username)
    expect(channels_index).to have_channel(dm_channel_1)
    expect(channels_index).to have_no_channel(inaccessible_dm_channel_1)
    expect(channels_index).to have_no_channel(category_channel_1)
    dm_row = PageObjects::Components::Chat::ChannelRow.new(dm_channel_1.id)
    expect(dm_row.component).to have_css(".chat-channel__last-message", text: dm_message.message)

    find("#c-footer-channels").click
    expect(page).to have_current_path("/chat/channels")
    expect(page.find(".public-channels")).to have_content(category_channel_1.name)
    channel_row = PageObjects::Components::Chat::ChannelRow.new(category_channel_1.id)
    expect(channel_row.component).to have_no_css(".chat-channel__last-message")
  end

  it "sorts public channels alphabetically with unreads and by slug when titles contain emojis" do
    channel_1 = Fabricate(:category_channel, name: "a channel")
    channel_2 = Fabricate(:category_channel, name: "b channel")
    channel_3 = Fabricate(:category_channel, name: "c channel")
    channel_4 = Fabricate(:category_channel, name: "d channel")
    [channel_1, channel_2, channel_3, channel_4].each { |channel| channel.add(current_user) }

    Jobs.run_immediately!
    sender = Fabricate(:user)
    [channel_1, channel_2].each_with_index do |channel, index|
      message =
        Fabricate(
          :chat_message,
          chat_channel: channel,
          user: sender,
          created_at: (10 - 5 * index).minutes.ago,
        )
      channel.update!(last_message: message, messages_count: 1)
      channel.add(sender).mark_read!(message.id)
    end
    Fabricate(
      :chat_message_with_service,
      chat_channel: channel_4,
      message: "Hey @#{current_user.username}",
      user: sender,
    )

    read_message = Fabricate(:chat_message, chat_channel: channel_3, user: current_user)
    channel_3.update!(last_message: read_message, messages_count: 1)
    channel_3.membership_for(current_user).mark_read!(read_message.id)

    visit("/chat/channels")
    expect(channels_index).to have_unread_channel(channel_1)
    expect(channels_index).to have_unread_channel(channel_2)
    expect(channels_index).to have_unread_channel(channel_4, count: 1, urgent: true)

    expect(page.find("#public-channels a:nth-child(1)")["data-chat-channel-id"]).to eq(
      channel_1.id.to_s,
    )
    expect(page.find("#public-channels a:nth-child(2)")["data-chat-channel-id"]).to eq(
      channel_2.id.to_s,
    )
    expect(page.find("#public-channels a:nth-child(3)")["data-chat-channel-id"]).to eq(
      channel_3.id.to_s,
    )
    expect(page.find("#public-channels a:nth-child(4)")["data-chat-channel-id"]).to eq(
      channel_4.id.to_s,
    )

    channel_1.update!(name: ":pear: a channel")
    channel_2.update!(name: ":apple: b channel")
    visit("/chat/channels")
    expect(page.find("#public-channels a:nth-child(1)")["data-chat-channel-id"]).to eq(
      channel_1.id.to_s,
    )
    expect(page.find("#public-channels a:nth-child(2)")["data-chat-channel-id"]).to eq(
      channel_2.id.to_s,
    )
  end

  context "when long pressing a channel row" do
    fab!(:category_channel_1, :category_channel)

    let(:channel_row) { PageObjects::Components::Chat::ChannelRow.new(category_channel_1.id) }

    before { category_channel_1.add(current_user) }

    # TODO (select-kit-replacement-cleanup): Remove this old submenu's example after rollout.
    it "changes the notification level from the menu submenu" do
      SiteSetting.enable_new_select_controls = false

      visit("/chat/channels")
      channel_row.long_press
      expect(page).to have_css(".fk-d-menu-modal .chat-channel-sidebar-link-menu")

      find(".chat-channel-sidebar-link-menu__open-notification-settings").click
      find(".chat-channel-sidebar-link-menu__notification-level-never").click
      expect(page).to have_no_css(".chat-channel-sidebar-link-menu__notification-level-never")
      expect(category_channel_1.membership_for(current_user).reload.notification_level).to eq(
        "never",
      )
    end

    context "with the new select controls" do
      with_select_controls(true)

      let(:level) do
        PageObjects::Components::UiKit::DSelect.by_identifier("chat-channel-notification-level")
      end

      it "opens the long-press menu on public and DM rows to change notifications and leave" do
        visit("/chat/channels")

        channel_row.long_press
        expect(page).to have_css(".fk-d-menu-modal .chat-channel-sidebar-link-menu")
        level.open_trigger
        level.select("never")

        expect(page).to have_no_css(".chat-channel-sidebar-link-menu__notification-level")
        expect(category_channel_1.membership_for(current_user).reload.notification_level).to eq(
          "never",
        )

        channel_row.long_press
        find(".chat-channel-sidebar-link-menu__leave-channel").click
        expect(page).to have_current_path("/chat/browse/open")

        visit("/chat/channels")
        expect(find("#public-channels")).to have_no_css(
          channels_index.channel_row_selector(category_channel_1),
        )

        dm_channel_1 = Fabricate(:direct_message_channel, users: [current_user])
        dm_channel_row = PageObjects::Components::Chat::ChannelRow.new(dm_channel_1.id)
        visit("/chat/direct-messages")
        dm_channel_row.long_press
        expect(page).to have_css(".fk-d-menu-modal .chat-channel-sidebar-link-menu")
      end
    end
  end

  it "redirects /chat according to chat_preferred_index and feature availability" do
    visit("/chat")
    expect(page).to have_current_path("/chat/channels")

    SiteSetting.chat_preferred_index = "my_threads"
    SiteSetting.chat_threads_enabled = false
    visit("/chat")
    expect(page).to have_current_path("/chat/browse/open")

    SiteSetting.chat_threads_enabled = true
    channel = Fabricate(:chat_channel, threading_enabled: true)
    channel.add(current_user)
    visit("/chat")
    expect(page).to have_current_path("/chat/browse/open")

    other_user = Fabricate(:user)
    channel.add(other_user)
    thread = Fabricate(:chat_thread, channel: channel, original_message_user: current_user)
    reply = Fabricate(:chat_message, chat_channel: channel, thread: thread, user: other_user)
    channel.update!(last_message_id: thread.original_message_id, messages_count: 1)
    channel.membership_for(current_user).mark_read!(thread.original_message_id)
    thread.add(current_user).mark_read!(thread.original_message_id)
    thread.add(other_user).mark_read!(reply.id)
    thread.update_last_message_id!
    thread.set_replies_count_cache(1, update_db: true)

    visit("/chat")
    expect(page).to have_current_path("/chat/threads")

    SiteSetting.chat_preferred_index = "direct_messages"
    visit("/chat")
    expect(page).to have_current_path("/chat/direct-messages")

    SiteSetting.direct_message_enabled_groups = Group::AUTO_GROUPS[:staff]
    visit("/chat")
    expect(page).to have_current_path("/chat/browse/open")
  end
end
