# frozen_string_literal: true

RSpec.describe "Channel - Info - Members page" do
  let(:chat_page) { PageObjects::Pages::Chat.new }

  fab!(:current_user, :user)
  fab!(:channel_1, :category_channel)

  before do
    SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:everyone]
    SiteSetting.direct_message_enabled_groups = Group::AUTO_GROUPS[:everyone]
    chat_system_bootstrap(current_user)
    sign_in(current_user)
  end

  context "for category channel access and empty membership" do
    it "loads members page without add button for authorized users and redirects unauthorized users" do
      chat_page.visit_channel_members(channel_1)

      expect(page).to have_current_path("/chat/c/#{channel_1.slug}/#{channel_1.id}/info/members")
      expect(page).to have_css(".c-channel-members")
      expect(chat_page).to have_no_css(".c-channel-members__add-member")

      SiteSetting.chat_allowed_groups = Fabricate(:group).id
      chat_page.visit_channel_members(channel_1)

      expect(page).to have_current_path("/latest")
    end
  end

  context "as authorized user with members" do
    fab!(:cat) { Fabricate(:user, username: "cat") }

    before do
      channel_1.add(current_user)
      channel_1.add(cat)
    end

    it "filters members, renders user status, and loads more members on scroll" do
      SiteSetting.enable_user_status = true
      current_user.set_status!("walking the dog", "dog")

      chat_page.visit_channel_members(channel_1)
      expect(page).to have_selector(".c-channel-members__list-item", count: 2)
      find(".c-channel-members__filter").fill_in(with: "cat")

      expect(page).to have_selector(".c-channel-members__list-item", count: 1)
      expect(page).to have_selector(".c-channel-members__list-item", text: "cat")

      find(".c-channel-members__filter").fill_in(with: current_user.username)
      expect(page).to have_selector(
        ".c-channel-members__list-item .user-status-message img[alt='#{current_user.user_status.emoji}']",
      )

      19.times { channel_1.add(Fabricate(:user)) }
      Jobs::Chat::UpdateChannelUserCount.new.execute(chat_channel_id: channel_1.id)

      # short enough that the first page overflows and doesn't trigger a fill load
      resize_window(height: 600) do
        chat_page.visit_channel_members(channel_1)

        expect(page).to have_css("li.c-channel-members__list-item", count: 20)

        page.execute_script("window.scrollTo(0, document.body.scrollHeight)")

        expect(page).to have_css("li.c-channel-members__list-item", count: 21)
      end
    end
  end

  context "when group DM channel" do
    fab!(:channel_1) do
      Fabricate(
        :direct_message_channel,
        slug: "test-channel",
        users: [current_user, Fabricate(:user), Fabricate(:user)],
        group: true,
      )
    end

    it "allows to add members" do
      new_user = Fabricate(:user)
      chat_page.visit_channel_members(channel_1)
      chat_page.find(".c-channel-members__add-member").click
      chat_page.find(".chat-message-creator__members-input").fill_in(with: new_user.username)
      chat_page.find(".chat-message-creator__list-item").click
      chat_page.find(".add-to-channel").click

      expect(chat_page).to have_current_path("/chat/c/#{channel_1.slug}/#{channel_1.id}")
      expect(chat_page).to have_text(
        :all,
        I18n.t(
          "chat.channel.users_invited_to_channel",
          invited_users: "@#{new_user.username}",
          inviting_user: "@#{current_user.username}",
          count: 1,
        ),
      )
    end
  end

  context "when 1:1 DM channel" do
    fab!(:channel_1) do
      Fabricate(
        :direct_message_channel,
        slug: "test-channel",
        users: [current_user, Fabricate(:user)],
        group: false,
      )
    end

    it "enforces group chat member limits and allows adding members when there are no channel messages" do
      new_user = Fabricate(:user)
      original_max_users = SiteSetting.chat_max_direct_message_users

      SiteSetting.chat_max_direct_message_users = 1
      chat_page.visit_channel_members(channel_1)
      expect(page).to have_css(".c-channel-members__list-item", text: current_user.username)
      expect(chat_page).to have_no_add_member_button

      current_user.update!(admin: true)
      chat_page.visit_channel_members(channel_1)
      expect(chat_page).to have_add_member_button

      current_user.update!(admin: false)
      SiteSetting.chat_max_direct_message_users = original_max_users
      chat_page.visit_channel_members(channel_1)
      expect(chat_page).to have_add_member_button

      chat_page.find(".c-channel-members__add-member").click
      chat_page.find(".chat-message-creator__members-input").fill_in(with: new_user.username)
      chat_page.find(".chat-message-creator__list-item").click
      chat_page.find(".add-to-channel").click

      expect(chat_page).to have_current_path("/chat/c/#{channel_1.slug}/#{channel_1.id}")
      expect(chat_page).to have_text(
        :all,
        I18n.t(
          "chat.channel.users_invited_to_channel",
          invited_users: "@#{new_user.username}",
          inviting_user: "@#{current_user.username}",
          count: 1,
        ),
      )

      chat_page.visit_channel_members(channel_1)
      expect(page).to have_css(".c-channel-members__list-item", text: new_user.username)
      expect(chat_page).to have_no_add_member_button
    end
  end

  describe "removing members" do
    fab!(:current_user, :admin)
    fab!(:extra_member, :user)
    fab!(:other_participant, :user)
    fab!(:group_dm_channel) do
      Fabricate(
        :direct_message_channel,
        slug: "test-group-channel",
        users: [current_user, Fabricate(:user), Fabricate(:user)],
        group: true,
      )
    end
    fab!(:one_on_one_dm_channel) do
      Fabricate(
        :direct_message_channel,
        slug: "test-dm-channel",
        users: [current_user, other_participant],
        group: false,
      )
    end

    before { channel_1.add(extra_member) }

    it "allows removing members in category and group DM channels but not in one-on-one DMs" do
      chat_page.visit_channel_members(channel_1)
      expect(chat_page).to have_css(".c-channel-members__list-item .remove-member")

      chat_page.visit_channel_members(group_dm_channel)
      expect(chat_page).to have_css(".c-channel-members__list-item .remove-member")

      chat_page.visit_channel_members(one_on_one_dm_channel)
      expect(chat_page).to have_css(
        ".c-channel-members__list-item",
        text: other_participant.username,
      )
      expect(chat_page).to have_no_css(".c-channel-members__list-item .remove-member")
    end
  end

  context "when on mobile", mobile: true do
    it "has a tab for the settings" do
      chat_page.visit_channel_members(channel_1)

      expect(page).to have_css(
        ".c-channel-info__nav a[href='/chat/c/#{channel_1.slug}/#{channel_1.id}/info/settings']",
      )
    end
  end
end
