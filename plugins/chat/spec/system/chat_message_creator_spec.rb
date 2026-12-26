# frozen_string_literal: true

RSpec.describe "Chat message creator" do
  let(:chat_page) { PageObjects::Pages::Chat.new }

  fab!(:current_user, :user)

  before do
    SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:everyone]
    SiteSetting.direct_message_enabled_groups = Group::AUTO_GROUPS[:everyone]
    SiteSetting.chat_max_direct_message_users = 3
    chat_system_bootstrap
    sign_in(current_user)
  end

  it "lists preloaded channels, filters channels, users, and DMs, hides create group when filtered, and shows user status" do
    SiteSetting.enable_user_status = true
    current_user.set_status!("gone surfing", "ocean")

    channel_1 = Fabricate(:chat_channel)
    channel_2 = Fabricate(:chat_channel)
    channel_1.add(current_user)
    channel_2.add(current_user)

    user_1 = Fabricate(:user)
    user_2 = Fabricate(:user)

    dm_channel_1 = Fabricate(:direct_message_channel, users: [current_user])
    dm_channel_2 =
      Fabricate(
        :direct_message_channel,
        users: [current_user, Fabricate(:user), Fabricate(:user, username: "user_1")],
      )

    visit("/")
    chat_page.open_new_message

    expect(chat_page.message_creator).to be_listing(channel_1)
    expect(chat_page).to have_css("#new-group-chat")

    chat_page.message_creator.filter(channel_2.title)
    expect(chat_page).to have_no_css("#new-group-chat")
    expect(chat_page.message_creator).to be_listing(channel_2)
    expect(chat_page.message_creator).to be_not_listing(channel_1)

    chat_page.message_creator.filter(user_2.username)
    expect(chat_page.message_creator).to be_listing(user_2)
    expect(chat_page.message_creator).to be_not_listing(user_1)

    chat_page.message_creator.filter("user_1")
    expect(chat_page.message_creator).to be_listing(dm_channel_2)
    expect(chat_page.message_creator).to be_not_listing(dm_channel_1)

    chat_page.message_creator.filter(current_user.username)
    expect(chat_page.message_creator).to be_listing(current_user)
    expect(chat_page.message_creator.component).to have_css(
      "#{chat_page.message_creator.build_row_selector(current_user)} " \
        ".user-status-message img[alt='#{current_user.user_status.emoji}']",
    )
  end

  it "hides create group option when group chats are disabled for members" do
    SiteSetting.chat_max_direct_message_users = 1

    visit("/")
    chat_page.open_new_message

    expect(chat_page).to have_no_css("#new-group-chat")
  end

  it "creates group messages from users or a user group and enforces the member limit" do
    user_1 = Fabricate(:user)
    user_2 = Fabricate(:user)
    user_3 = Fabricate(:user)
    user_4 = Fabricate(:user)
    small_group = Fabricate(:public_group, users: [user_1, user_2])
    large_group = Fabricate(:public_group, users: [user_1, user_2, user_3])

    visit("/")
    chat_page.prefers_full_page
    chat_page.open_new_message
    chat_page.find("#new-group-chat").click
    chat_page.find(".chat-message-creator__new-group-header__input").fill_in(with: "hamsters")
    chat_page.find(".chat-message-creator__members-input").fill_in(with: user_4.username)
    chat_page.message_creator.click_row(user_4)
    chat_page.find(".chat-message-creator__members-input").fill_in(with: large_group.name)
    chat_page.message_creator.click_row(large_group)

    expect(chat_page.message_creator).to have_css("div[data-disabled]")
    expect(chat_page.message_creator).to be_listing(large_group)
    chat_page.message_creator.click_row(large_group)
    expect(chat_page.message_creator).to be_listing(large_group)

    visit("/")
    chat_page.open_new_message
    chat_page.find("#new-group-chat").click
    chat_page.find(".chat-message-creator__new-group-header__input").fill_in(with: "cats")
    chat_page.find(".chat-message-creator__members-input").fill_in(with: user_1.username)
    chat_page.message_creator.click_row(user_1)
    chat_page.find(".chat-message-creator__members-input").fill_in(with: user_2.username)
    chat_page.message_creator.click_row(user_2)
    page.find(".create-chat-group").click

    expect(page).to have_current_path(%r{/chat/c/cats/\d+})

    visit("/")
    chat_page.open_new_message
    chat_page.find(".chat-message-creator__search-input__input").fill_in(with: small_group.name)
    chat_page.message_creator.click_row(small_group)
    chat_page.find(".chat-message-creator__new-group-header__input").fill_in(with: "dogs")
    chat_page.find(".create-chat-group").click

    expect(page).to have_current_path(%r{/chat/c/dogs/\d+})
  end
end
