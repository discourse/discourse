# frozen_string_literal: true

module PageObjects
  module Components
    class DocCategorySidebar < NavigationMenu::Sidebar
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
