# frozen_string_literal: true

module PageObjects
  module Components
    class DocCategorySidebar < NavigationMenu::Sidebar
      def open_index
        find(".doc-index-button").click
      end

      def open_index_with_keyboard
        find(".doc-index-button").send_keys(:enter)
      end

      def has_focused_index_link?
        has_css?(".sidebar-hamburger-dropdown .docs-sidebar-nav-link:focus")
      end

      def has_focused_index_button?
        has_css?(".doc-index-button:focus[aria-expanded='false']")
      end

      def has_index_before_filters?
        has_css?(
          ".mobile-tab-bar__views .doc-index-button + .mobile-tab-bar__view-group #navigation-bar",
        )
      end

      def has_no_index_button?
        has_no_css?(".doc-index-button")
      end

      def has_link_in_section?(title, section, href:)
        selector = sidebar_section_selector("discourse-docs-sidebar__#{Slug.for(section)}")
        has_css?("#{selector} a[href=#{href.to_json}]", exact_text: title)
      end

      def has_empty_preview?
        has_css?(
          ".discourse-docs-sidebar-panel",
          exact_text: I18n.t("js.documentation.sidebar.empty"),
        )
      end
    end
  end
end
