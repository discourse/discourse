# frozen_string_literal: true

RSpec.describe "Chat channel sidebar context menu" do
  fab!(:current_user, :user)
  fab!(:channel_1, :chat_channel)

  let(:chat_page) { PageObjects::Pages::Chat.new }
  let(:chat_sidebar_page) { PageObjects::Pages::ChatSidebar.new }

  before do
    chat_system_bootstrap
    channel_1.add(current_user)
    sign_in(current_user)
  end

  context "when using the channel menu" do
    it "returns focus to the menu button on Escape" do
      chat_page.visit_channel(channel_1)
      menu = chat_sidebar_page.open_channel_hover_menu(channel_1)
      expect(page).to have_css(menu.portal_with_identifier_selector)

      page.send_keys(:escape)

      expect(page).to have_no_css(menu.portal_with_identifier_selector)
      expect(menu.component).to match_css(":focus")
    end

    it "toggles the star and opens settings from the regular channel list" do
      chat_page.visit_channel(channel_1)
      chat_sidebar_page.toggle_star_channel(channel_1)

      within(chat_sidebar_page.starred_section) do
        expect(page).to have_css(".channel-#{channel_1.id}")
      end
      expect(channel_1.membership_for(current_user).starred).to be_truthy

      chat_sidebar_page.toggle_star_channel(channel_1)

      expect(chat_sidebar_page).to have_no_starred_channels_section
      expect(channel_1.membership_for(current_user).starred).to be_falsy

      chat_sidebar_page.open_channel_settings(channel_1)
      expect(page).to have_current_path("/chat/c/#{channel_1.slug}/#{channel_1.id}/info/settings")
    end
  end

  context "in the topic hamburger" do
    fab!(:post)

    before do
      SiteSetting.mobile_footer_navigation = false
      SiteSetting.chat_separate_sidebar_mode = "never"
    end

    def center_of(element)
      wait_for_animation(element)
      rect = element.native.bounding_box
      { x: rect["x"] + rect["width"] / 2, y: rect["y"] + rect["height"] / 2 }
    end

    it "stars a channel with a long press on mobile", mobile: true do
      visit(post.topic.url)
      find("#toggle-hamburger-menu").click
      row = chat_sidebar_page.channels_section.find(".channel-#{channel_1.id}")
      row.native.scroll_into_view_if_needed
      expect(row).to match_css(".sidebar-section-link", obscured: false)
      point = center_of(row)
      page.driver.with_browser_page do |browser|
        browser
          .touchscreen
          .drag(from: point, to: point) do
            expect(page).to have_css(".chat-channel-sidebar-link-menu__star-channel")
          end
      end
      dialog = find("[role='dialog'][aria-label='#{I18n.t("js.chat.open_channel_menu")}']")
      star = center_of(dialog.find(".chat-channel-sidebar-link-menu__star-channel"))
      tap_screen_at(star[:x], star[:y])

      expect(chat_sidebar_page.starred_section).to have_css(".channel-#{channel_1.id}")
      expect(page).to have_current_path(post.topic.relative_url)
    end

    it "dismisses the context menu when the same channel opens in the drawer" do
      page.current_window.resize_to(700, 800)
      visit(post.topic.url)
      find(".btn-sidebar-toggle").click
      link = chat_sidebar_page.channels_section.find(".channel-#{channel_1.id}")
      link.right_click
      expect(page).to have_css(".chat-channel-sidebar-link-menu")

      link.click

      expect(page).to have_css(".chat-drawer.is-expanded")
      expect(page).to have_no_css(".chat-channel-sidebar-link-menu")
    end

    it "stars a channel with a right-click on narrow desktop" do
      page.current_window.resize_to(700, 800)
      visit(post.topic.url)
      find(".btn-sidebar-toggle").click
      chat_sidebar_page.channels_section.find(".channel-#{channel_1.id}").right_click
      find(".chat-channel-sidebar-link-menu__star-channel").click

      expect(chat_sidebar_page.starred_section).to have_css(".channel-#{channel_1.id}")
      expect(page).to have_current_path(post.topic.relative_url)
    end
  end

  context "when leaving a channel" do
    fab!(:channel_2, :chat_channel)

    before { channel_2.add(current_user) }

    it "removes the channel from sidebar and redirects to another channel" do
      chat_page.visit_channel(channel_1)

      chat_sidebar_page.remove_channel(channel_1)

      expect(chat_sidebar_page).to have_no_channel(channel_1)
      expect(page).to have_current_path(chat.channel_path(channel_2.slug, channel_2.id))
    end

    context "when removing the last followed channel" do
      fab!(:dm_channel) do
        Fabricate(:direct_message_channel, users: [current_user, Fabricate(:user)])
      end

      before do
        channel_1.membership_for(current_user).update!(following: false)
        channel_2.membership_for(current_user).update!(following: false)
      end

      it "redirects to browse page" do
        chat_page.visit_channel(dm_channel)
        chat_sidebar_page.remove_channel(dm_channel)

        expect(chat_sidebar_page).to have_no_channel(dm_channel)
        expect(page).to have_current_path("/chat/browse/open")
      end
    end

    context "when removing a channel with another public channel available" do
      fab!(:dm_channel) do
        Fabricate(:direct_message_channel, users: [current_user, Fabricate(:user)])
      end

      before { channel_2.membership_for(current_user).update!(following: false) }

      it "redirects to the remaining public channel" do
        chat_page.visit_channel(dm_channel)
        chat_sidebar_page.remove_channel(dm_channel)

        expect(chat_sidebar_page).to have_no_channel(dm_channel)
        expect(page).to have_current_path(chat.channel_path(channel_1.slug, channel_1.id))
      end
    end

    context "when removing a group dm channel" do
      fab!(:group_dm_channel) do
        Fabricate(
          :direct_message_channel,
          users: [current_user, Fabricate(:user), Fabricate(:user)],
        )
      end

      it "removes the channel from sidebar but membership remains" do
        chat_page.visit_channel(group_dm_channel)
        chat_sidebar_page.remove_channel(group_dm_channel)

        expect(chat_sidebar_page).to have_no_channel(group_dm_channel)
        expect(group_dm_channel.membership_for(current_user)).to be_present
        expect(group_dm_channel.membership_for(current_user).following).to be_falsy
      end
    end
  end

  context "when changing notification settings" do
    it "switches notifications to never and back to mentions" do
      chat_page.visit_channel(channel_1)
      membership = channel_1.membership_for(current_user)

      %w[never mention].each do |level|
        chat_sidebar_page.open_notification_settings(channel_1)
        chat_sidebar_page.set_notification_level(level)

        expect(membership.reload.notification_level).to eq(level)
      end
    end

    it "changes notification level to always" do
      channel_1.membership_for(current_user).update!(notification_level: "never")

      chat_page.visit_channel(channel_1)

      chat_sidebar_page.open_notification_settings(channel_1)
      chat_sidebar_page.set_notification_level("always")

      expect(channel_1.membership_for(current_user).reload.notification_level).to eq("always")
    end

    it "highlights the current notification level" do
      channel_1.membership_for(current_user).update!(notification_level: "mention")

      chat_page.visit_channel(channel_1)

      menu = chat_sidebar_page.open_notification_settings(channel_1)

      expect(menu).to have_option(
        ".chat-channel-sidebar-link-menu__notification-level-mention.-selected",
      )
    end
  end

  context "when muting and unmuting a channel" do
    it "mutes an unmuted channel until it is unmuted" do
      chat_page.visit_channel(channel_1)

      chat_sidebar_page.mute_channel(channel_1)

      membership = channel_1.membership_for(current_user).reload
      expect(membership.muted).to eq(true)
      expect(membership.muted_until).to be_nil
    end

    it "mutes a channel for a duration" do
      chat_page.visit_channel(channel_1)

      chat_sidebar_page.mute_channel(channel_1, "1_hour")

      membership = channel_1.membership_for(current_user).reload
      expect(membership.muted).to eq(true)
      expect(membership.muted_until).to be_within(1.minute).of(1.hour.from_now)
    end

    it "shows when a timed mute ends and can remove it" do
      channel_1.membership_for(current_user).update!(muted: true, muted_until: 1.hour.from_now)

      chat_page.visit_channel(channel_1)

      menu = chat_sidebar_page.open_channel_hover_menu(channel_1)

      expect(menu).to have_option(
        ".chat-channel-sidebar-link-menu__unmute-channel .chat-channel-sidebar-link-menu__muted-until",
      )
      menu.option(".chat-channel-sidebar-link-menu__unmute-channel").click
      expect(page).to have_no_css(".chat-channel-sidebar-link-menu__unmute-channel")

      membership = channel_1.membership_for(current_user).reload
      expect(membership.muted).to eq(false)
      expect(membership.muted_until).to be_nil
    end

    it "doesn't show unread indicators when channel is muted" do
      other_user = Fabricate(:user)
      channel_1.add(other_user)

      chat_page.visit_channel(channel_1)

      chat_sidebar_page.mute_channel(channel_1)

      Fabricate(:chat_message_with_service, chat_channel: channel_1, user: other_user)

      expect(chat_sidebar_page).to have_no_unread_channel(channel_1)
    end
  end
end
