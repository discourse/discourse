# frozen_string_literal: true

module PageObjects
  module Pages
    class ChatDrawer < PageObjects::Pages::Base
      VISIBLE_DRAWER = ".chat-drawer.is-expanded"

      def channels_index
        @channels_index ||= ::PageObjects::Components::Chat::ChannelsIndex.new(VISIBLE_DRAWER)
      end

      def messages
        @messages ||= PageObjects::Components::Chat::Messages.new(VISIBLE_DRAWER)
      end

      def browse
        @browse ||= ::PageObjects::Pages::ChatBrowse.new(".c-drawer-routes.--browse")
      end

      def open_browse
        mouseout
        channels_index.open_browse
      end

      def close
        mouseout
        find("#{VISIBLE_DRAWER} .c-navbar__close-drawer-button").click
      end

      def back
        mouseout
        find("#{VISIBLE_DRAWER} .c-navbar__back-button").click
      end

      def collapse
        mouseout
        find("#{VISIBLE_DRAWER} .c-navbar__toggle-drawer-button").click
      end

      def expand
        mouseout
        find(".chat-drawer:not(.is-expanded) .c-navbar").click
      end

      def toggle_button_width
        page.evaluate_script(<<~JS)
          document
            .querySelector(".c-navbar__toggle-drawer-button")
            .getBoundingClientRect().width
        JS
      end

      # while collapsed the toggle button is only revealed to keyboard users
      def focus_toggle_button
        page.send_keys(:tab) # so the browser treats the next focus as keyboard driven
        page.execute_script(<<~JS)
          document
            .querySelector(".chat-drawer:not(.is-expanded) .c-navbar__toggle-drawer-button")
            .focus()
        JS
      end

      def expand_with_keyboard
        find(".c-navbar__toggle-drawer-button:focus").send_keys(:enter)
      end

      def visit_index
        visit("/")
        PageObjects::Pages::Chat.new.open_from_header
      end

      def visit_channel(channel)
        visit_index
        open_channel(channel)
      end

      def visit_direct_messages
        # The header is usable before window.load, which also waits for unused
        # resources such as the mobile stylesheet on desktop.
        page.driver.with_playwright_page do |playwright_page|
          playwright_page.goto("#{page.server_url}/", waitUntil: "domcontentloaded")
        end
        page.assert_selector("#main.ember-application", visible: :all)
        PageObjects::Pages::Chat.new.open_from_header
        click_direct_messages
      end

      def visit_user_threads
        visit_index
        click_user_threads
      end

      def visit_browse
        visit_index
        open_browse
      end

      def open_chat_search
        find("#c-footer-search").click
      end

      def open_channel(channel)
        channels_index.open_channel(channel)
        has_no_css?(".chat-skeleton")
      end

      def join_channel
        find("#{VISIBLE_DRAWER} .toggle-channel-membership-button.-join").click
      end

      def click_preview_card_login
        find(
          "#{VISIBLE_DRAWER} .chat-channel-preview-card .btn",
          text: I18n.t("js.chat.channel.preview_card.log_in"),
        ).click
      end

      def open_channel_row(channel)
        find("#{VISIBLE_DRAWER} .chat-channel-row[data-chat-channel-id='#{channel.id}']").click
        has_no_css?(".chat-skeleton")
      end

      def has_channel?(channel)
        channels_index.has_channel?(channel)
      end

      def has_no_channel?(channel)
        channels_index.has_no_channel?(channel)
      end

      def has_no_channel_list_options_button?
        channels_index.has_no_channel_list_options_button?
      end

      def has_channel_at_position?(channel, position)
        find(
          "#{VISIBLE_DRAWER} .chat-channel-row:nth-child(#{position})[data-chat-channel-id='#{channel.id}']",
        )
      end

      def has_unread_channel?(channel)
        channels_index.has_unread_channel?(channel)
      end

      def has_no_unread_channel?(channel)
        channels_index.has_no_unread_channel?(channel)
      end

      def has_urgent_channel?(channel)
        channels_index.has_unread_channel?(channel, urgent: true)
      end

      def has_user_threads_section?
        has_css?("#c-footer-threads")
      end

      def has_no_user_threads_section?
        has_no_css?("#c-footer-threads")
      end

      def has_unread_user_threads?
        has_css?("#c-footer-threads .c-unread-indicator")
      end

      def has_no_unread_user_threads?
        has_no_css?("#c-footer-threads .c-unread-indicator")
      end

      def click_channels
        find("#c-footer-channels").click
      end

      def click_direct_messages
        find("#c-footer-direct-messages").click
      end

      def click_user_threads
        find("#c-footer-threads").click
      end

      def click_starred_channels
        find("#c-footer-starred").click
      end

      def maximize
        mouseout
        find("#{VISIBLE_DRAWER} .c-navbar__full-page-button").click
      end

      def has_open_thread?(thread = nil)
        has_css?("html.has-drawer-chat")

        if thread
          has_css?("#{VISIBLE_DRAWER} .chat-thread[data-id='#{thread.id}']")
        else
          has_css?("#{VISIBLE_DRAWER} .chat-thread")
        end
      end

      def has_open_channel?(channel)
        has_css?("html.has-drawer-chat")
        has_css?("#{VISIBLE_DRAWER} .chat-channel.--loaded[data-id='#{channel.id}']")
      end

      def has_channel_settings?
        has_css?("html.has-drawer-chat")
        has_css?("#{VISIBLE_DRAWER} .c-channel-settings")
      end

      def has_channel_preferences?
        has_css?("html.has-drawer-chat")
        has_css?("#{VISIBLE_DRAWER} .c-channel-preferences")
      end

      def has_channel_members?
        has_css?("html.has-drawer-chat")
        has_css?("#{VISIBLE_DRAWER} .c-channel-members")
      end

      def has_open_channels?
        has_css?("html.has-drawer-chat")
        has_css?("#{VISIBLE_DRAWER} .public-channels")
      end

      def has_open_starred_channels?
        has_css?("html.has-drawer-chat")
        has_css?("#{VISIBLE_DRAWER} .starred-channels")
      end

      def has_open_direct_messages?
        has_css?("html.has-drawer-chat")
        has_css?("#{VISIBLE_DRAWER} .direct-message-channels")
      end

      def has_open_chat_search?
        has_css?("html.has-drawer-chat")
        has_css?("#{VISIBLE_DRAWER} .c-search")
      end

      def has_open_user_threads?
        has_css?("html.has-drawer-chat")
        has_css?("#{VISIBLE_DRAWER} .c-user-threads")
      end

      def has_open_thread_list?
        has_css?("html.has-drawer-chat")
        has_css?("#{VISIBLE_DRAWER} .chat-thread-list")
      end

      def open_thread_list
        find(thread_list_button_selector).click
      end

      def thread_list_button_selector
        ".c-navbar__threads-list-button"
      end

      def has_unread_thread_indicator?(count:)
        has_css?("#{thread_list_button_selector}.has-unreads") &&
          has_css?(
            ".chat-thread-header-unread-indicator .chat-thread-header-unread-indicator__number",
            text: count.to_s,
          )
      end

      def has_no_unread_thread_indicator?
        has_no_css?("#{thread_list_button_selector}.has-unreads")
      end

      def has_direct_message_channels_section?
        has_css?(".direct-message-channels-section")
      end

      private

      def mouseout
        # Ensure that the mouse is not hovering over the drawer
        # and that the message actions menu is closed.
        # This check is essential because the message actions menu might partially
        # overlap with the header, making certain buttons inaccessible.
        PageObjects::Components::Logo.new.hover
      end
    end
  end
end
