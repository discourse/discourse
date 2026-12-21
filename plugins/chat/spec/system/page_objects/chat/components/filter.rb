# frozen_string_literal: true

module PageObjects
  module Components
    module Chat
      class Filter < PageObjects::Components::Base
        def filter_bar
          locator(".chat-channel__filter-bar")
        end

        def not_available?
          PageObjects::Pages::ChatChannel.new.has_no_navbar_action?("search")
        end

        def toggle
          PageObjects::Pages::ChatChannel.new.click_navbar_action("search")
          self
        end

        def not_visible?
          filter_bar.wait_for(state: "hidden")
          filter_bar.hidden?
        end

        def visible?
          filter_bar.wait_for(state: "visible")
          filter_bar.visible?
        end

        def fill_in(query)
          filter_bar.locator("input").fill(query)
          self
        end

        def clear
          filter_bar.locator(".filter-input-clear-btn").click
          self
        end

        def has_no_state?
          has_no_css?(".chat-channel__filter-position")
        end

        def has_no_results?
          has_css?(".chat-channel__filter-no-results", text: I18n.t("js.chat.search.no_results"))
        end

        def has_state?(results: nil, position: nil)
          filter_bar.locator(".chat-channel__filter-position-total", hasText: results) &&
            filter_bar.locator(".chat-channel__filter-position-index", hasText: position)
        end

        def navigate_to_previous_result
          filter_bar.locator(".chat-channel__prev-result").click
          self
        end

        def navigate_to_next_result
          filter_bar.locator(".chat-channel__next-result").click
          self
        end
      end
    end
  end
end
