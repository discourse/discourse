# frozen_string_literal: true

module PageObjects
  module Pages
    class Search < PageObjects::Pages::Base
      def type_in_search(input)
        filter = find("input.full-page-search")
        filter.click
        filter.send_keys(:end)
        filter.send_keys(input)
        self
      end

      def type_in_search_menu(input)
        find(".search-input--header input").send_keys(input)
        self
      end

      # TODO (select-kit-replacement-cleanup): Drop the select-kit branch after rollout.
      def sort_order
        if find("#search-sort-by").matches_css?(".d-select", wait: 0)
          PageObjects::Components::UiKit::DSelect.at("#search-sort-by")
        else
          PageObjects::Components::SelectKit.new("#search-sort-by")
        end
      end

      def bulk_select_result_and_open_dropdown(topic)
        find(".search-info .bulk-select").click
        find(".fps-result .fps-topic[data-topic-id='#{topic.id}'] .bulk-select input").click
        find(".search-info .bulk-select-topics-dropdown-trigger").click
      end

      def click_search_menu_link
        find(".search-menu .results .search-link").click
      end

      def clear_search_input
        find("input.full-page-search").set("")
        self
      end

      def search_input
        find("input.full-page-search")
      end

      def has_result_count?
        has_selector?("#search-result-count")
      end

      def has_no_result_count?
        has_no_selector?("#search-result-count")
      end

      def click_search_button
        find(".search-cta").click
      end

      def click_search_type(type)
        find(".search-types__type[data-search-type='#{type}']").click
      end

      def has_active_search_type?(type)
        has_css?(".search-types__type.active[data-search-type='#{type}']")
      end

      def click_category_result(name)
        find(".fps-category-item", text: name).click
      end

      def has_category_result?(name)
        has_css?(".fps-category-item", text: name)
      end

      def has_user_result?(username)
        has_css?(".fps-user-item .username", text: username)
      end

      def expand_dropdown
        click_search_icon if !has_css?(".search-menu .search-menu-panel", wait: 0)
        self
      end

      def click_search_icon
        find(".d-header #search-button").click
        has_css?(is_mobile? ? ".search-container" : ".search-menu-container")
        self
      end

      def click_in_posts_by_user
        find(".search-menu-container .search-menu-assistant-item").click
      end

      def click_first_topic
        find(".topic-list-body tr:first-of-type").click
      end

      def has_search_menu_visible?
        page.has_css?(".search-menu .search-menu-panel", visible: true)
      end

      # This is used for cases like header and welcome banner search,
      # where we show the search results with a quick tip, but the panel
      # itself is not technically "visible" in CSS terms.
      def has_search_menu?
        page.has_css?(".search-menu .search-menu-panel", visible: false)
      end

      def has_no_search_menu_visible?
        page.has_no_css?(".search-menu .search-menu-panel")
      end

      SEARCH_ICON_SELECTOR = "#search-button.btn-icon"
      SEARCH_FIELD_SELECTOR = ".floating-search-input .search-menu"
      SEARCH_RESULT_SELECTOR = ".search-results .fps-result"

      def has_search_icon?
        page.has_selector?(SEARCH_ICON_SELECTOR, visible: true)
      end

      def has_no_search_icon?
        page.has_no_selector?(SEARCH_ICON_SELECTOR)
      end

      def has_search_field?
        page.has_selector?(SEARCH_FIELD_SELECTOR, visible: true)
      end

      def has_header_search_menu?
        page.has_css?("#{SEARCH_FIELD_SELECTOR} .search-menu-panel", visible: false)
      end

      def has_no_search_field?
        page.has_no_selector?(SEARCH_FIELD_SELECTOR)
      end

      def has_topic_title_for_first_search_result?(title)
        page.has_css?(".search-menu .results .search-result-topic", text: title)
      end

      def has_search_result?
        page.has_selector?(SEARCH_RESULT_SELECTOR)
      end

      def has_no_search_result?
        page.has_no_selector?(SEARCH_RESULT_SELECTOR)
      end

      def has_warning_message?
        page.has_selector?(".search-results .warning")
      end

      def has_found_no_results?
        page.has_css?(".search-menu-container .results .no-results")
      end

      def type_post_date(digits)
        find("#search-post-date").send_keys(digits)
        self
      end

      def has_post_date?(date)
        has_field?("search-post-date", with: date)
      end

      def search_term(id = "icon-search-input")
        page.find("##{id}").value
      end

      SEARCH_PAGE_SELECTOR = "body.search-page"

      def active?
        has_css?(SEARCH_PAGE_SELECTOR)
      end

      def not_active?
        has_no_css?(SEARCH_PAGE_SELECTOR)
      end

      def browser_search_shortcut
        page.send_keys([PLATFORM_KEY_MODIFIER, "f"])
      end
    end
  end
end
