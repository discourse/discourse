# frozen_string_literal: true

module PageObjects
  module Pages
    class ChatChannel < PageObjects::Pages::Base
      def composer
        @composer ||= PageObjects::Components::Chat::Composer.new(".chat-channel")
      end

      def messages
        @messages ||= PageObjects::Components::Chat::Messages.new(".chat-channel")
      end

      def filter
        @filter ||= PageObjects::Components::Chat::Filter.new
      end

      def selection_management
        @selection_management ||=
          PageObjects::Components::Chat::SelectionManagement.new(".chat-channel")
      end

      def has_selected_messages?(*messages)
        self.messages.has_selected_messages?(*messages)
      end

      def replying_to?(message)
        find(".chat-channel .chat-reply", text: message.message)
      end

      def type_in_composer(input)
        find(".chat-channel .chat-composer__input").click # makes helper more reliable by ensuring focus is not lost
        find(".chat-channel .chat-composer__input").send_keys(input)
      end

      def fill_composer(input)
        find(".chat-channel .chat-composer__input").click # makes helper more reliable by ensuring focus is not lost
        composer.fill_in(with: input)
      end

      def click_composer
        if has_no_css?(".dialog-overlay", wait: 0) # we can't click composer if a dialog is open, in case of error for exampel
          find(".chat-channel .chat-composer__input").click # ensures autocomplete is closed and not masking anything
        end
      end

      def click_send_message
        find(".chat-composer.is-send-enabled .chat-composer-button.-send").click
      end

      def join_channel
        find(".toggle-channel-membership-button.-join").click
      end

      def click_preview_card_login
        find(
          ".chat-channel-preview-card .btn",
          text: I18n.t("js.chat.channel.preview_card.log_in"),
        ).click
      end

      def message_by_id_selector(id)
        ".chat-channel .chat-messages-container .chat-message-container[data-id=\"#{id}\"]"
      end

      def message_by_id(id)
        find(message_by_id_selector(id))
      end

      def has_message_in_view?(message)
        has_css?(message_by_id_selector(message.id)) do |element|
          page.evaluate_script(<<~JS, element)
            (() => {
              const message = arguments[0];
              const bounds = message.getBoundingClientRect();
              const scroller = message.closest(".chat-messages-scroller").getBoundingClientRect();
              return bounds.top >= scroller.top - 1 && bounds.bottom <= scroller.bottom + 1;
            })()
          JS
        end
      end

      def has_last_visit_line_at_id?(id)
        find(".chat-message-separator[data-id=\"#{id}\"]").has_content?(
          I18n.t("js.chat.last_visit"),
        )
      end

      def has_no_last_visit_line?
        has_no_content?(I18n.t("js.chat.last_visit"))
      end

      def has_no_loading_skeleton?
        has_no_css?(".chat-skeleton")
      end

      # Scrolls to the top to load the previous page of messages.
      def scroll_to_top
        scroller =
          find(".chat-channel.--loaded #{PageObjects::Components::Chat::Messages::SELECTOR}")
        oldest_message_id =
          page.evaluate_script(
            'arguments[0].querySelector(".chat-message-container")?.dataset.id',
            scroller,
          )

        try_until_success do
          loaded = page.evaluate_script(<<~JS, scroller, oldest_message_id)
            ((scroller, oldestMessageId) => {
              const channel = scroller.closest(".chat-channel");
              const atStart = channel.classList.contains("is-empty") || scroller.querySelector(".all-loaded-message");
              if (atStart) {
                scroller.scrollTop = -scroller.scrollHeight;
                return true;
              }
              if (scroller.querySelector(".chat-message-container")?.dataset.id !== oldestMessageId) {
                return true;
              }
              // The channel can ignore the scroll event after positioning the initial page.
              if (!channel.classList.contains("loading")) {
                scroller.scrollTop = -scroller.scrollHeight;
                scroller.dispatchEvent(new Event("scroll"));
              }
              return false;
            })(...arguments)
          JS
          raise Capybara::ExpectationNotMet, "Older chat messages did not load" unless loaded
        end
      end

      def has_selection_management?
        has_css?(".chat-selection-management")
      end

      def expand_deleted_message(message)
        message_by_id(message.id).find(".chat-message-expand").click
      end

      def emoji(message, code)
        messages.emoji(message, code)
      end

      def expand_message_actions(message)
        hover_message(message)
        click_more_button
      end

      def hover_message(message)
        message = message_by_id(message.id)
        # Scroll to top of message so that the actions are not hidden
        page.scroll_to(message, align: :top)
        message.hover
        message
      end

      def react_to_message(message, emoji_name = nil)
        message = hover_message(message)

        if emoji_name
          message.find(".chat-message-actions [data-emoji-name=\"#{emoji_name}\"]").click
        else
          message.find(".chat-message-react-btn").click
        end
      end

      def bookmark_message(message)
        messages.bookmark(message)
      end

      def click_more_button
        find(".more-buttons").click
      end

      def edit_message(message, text = nil)
        messages.edit(message)
        send_message(message.message + " " + text) if text
      end

      def send_message(text = nil)
        text ||= fake_chat_message
        text = text.chomp if text.present? # having \n on the end of the string counts as an Enter keypress
        fill_composer(text)
        click_send_message
        expect(page).to have_no_css(".chat-message.-not-processed")
        text
      end

      def reply_to(message)
        messages.has_message?(id: message.id)

        if page.has_css?("html.mobile-view", wait: 0)
          messages.reply_to(message)
        else
          hover_message(message)
          find(".reply-btn").click
        end
      end

      def has_bookmarked_message?(message)
        find(message_by_id_selector(message.id) + ".-bookmarked")
      end

      def find_reaction(message, emoji)
        within(message_reactions_list(message)) { return find("[data-emoji-name=\"#{emoji}\"]") }
      end

      def click_quick_reaction(message, emoji_name)
        hover_message(message)
        find(".chat-message-actions [data-emoji-name=\"#{emoji_name}\"]").click
      end

      def open_emoji_picker(message)
        hover_message(message)
        find(".chat-message-react-btn").click
      end

      def find_quick_reaction(emoji_name)
        find(".chat-message-actions [data-emoji-name=\"#{emoji_name}\"]")
      end

      def has_reaction?(message, emoji, text = nil)
        within(message_reactions_list(message)) do
          has_css?("[data-emoji-name=\"#{emoji}\"]", text: text)
        end
      end

      def message_reactions_list(message)
        within(message_by_id(message.id)) { find(".chat-message-reaction-list") }
      end

      def has_reactions?(message)
        within(message_by_id(message.id)) { has_css?(".chat-message-reaction-list") }
      end

      def has_no_reactions?(message)
        within(message_by_id(message.id)) { has_no_css?(".chat-message-reaction-list") }
      end

      def click_reaction(message, emoji)
        find_reaction(message, emoji).click
      end

      def open_action_menu
        find(".chat-composer-dropdown__trigger-btn").click
      end

      def click_action_button(action_button_class)
        find(".chat-composer-dropdown__action-btn.#{action_button_class}").click
      end

      def has_thread_indicator?(message)
        message_thread_indicator(message).exists?
      end

      def has_no_thread_indicator?(message)
        message_thread_indicator(message).does_not_exist?
      end

      def message_thread_indicator(message)
        PageObjects::Components::Chat::ThreadIndicator.new(message_by_id_selector(message.id))
      end

      def open_thread_list
        find(thread_list_button_selector).click
        expect(PageObjects::Components::Chat::ThreadList.new).to have_loaded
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

      def has_join_channel_button?
        has_css?(".toggle-channel-membership-button.-join")
      end

      def has_anonymous_preview_card?
        has_css?(".chat-channel-preview-card.--anon")
      end

      def has_no_composer?
        has_no_css?(".chat-composer")
      end

      def has_no_search_button?
        has_no_css?(".c-navbar__filter")
      end

      def click_navbar_action(id)
        target = find(".c-navbar__#{id}-btn, .c-navbar__channel-menu-trigger")
        is_menu = target[:class].include?("c-navbar__channel-menu-trigger")
        target.click
        find(".c-navbar__channel-menu .c-navbar__#{id}-btn").click if is_menu
        self
      end

      def has_no_navbar_action?(id)
        if has_css?(".c-navbar__channel-menu-trigger", wait: 0)
          find(".c-navbar__channel-menu-trigger").click
          return has_no_css?(".c-navbar__channel-menu .c-navbar__#{id}-btn")
        end
        has_no_css?(".c-navbar__#{id}-btn")
      end

      def has_onboarding_banner_below_header?
        has_css?(".c-routes.--channel .chat-channel__overlays .admin-onboarding-banner") &&
          has_css?(".admin-onboarding-banner", count: 1)
      end

      def has_onboarding_banner_below_pinned_bar?
        has_css?(".chat-pinned-bar") &&
          has_css?(".chat-channel__overlays .admin-onboarding-banner") &&
          page.evaluate_script(<<~JS)
            document.querySelector(".chat-channel__overlays .admin-onboarding-banner").getBoundingClientRect().top >=
              document.querySelector(".chat-pinned-bar").getBoundingClientRect().bottom
          JS
      end

      def has_elevated_overlays?
        has_css?(".chat-channel__overlays.--over-content")
      end

      def has_no_elevated_overlays?
        has_no_css?(".chat-channel__overlays.--over-content")
      end

      def has_notices_below_onboarding_banner?
        has_css?(".chat-notices .chat-retention-reminder") && page.evaluate_script(<<~JS)
            document.querySelector(".chat-notices").getBoundingClientRect().top >=
              document.querySelector(".chat-channel__overlays .admin-onboarding-banner").getBoundingClientRect().bottom
          JS
      end

      def thread_list_button_selector
        ".c-navbar__threads-list-button"
      end

      private

      def message_thread_indicator_selector(message)
        "#{message_by_id_selector(message.id)} .chat-message-thread-indicator"
      end
    end
  end
end
