# frozen_string_literal: true

module PageObjects
  module Components
    class Logo < PageObjects::Pages::Base
      LINK_SELECTOR = ".d-header .title a"
      SELECTOR = "#site-logo"

      def link_visible?
        has_css?(LINK_SELECTOR, visible: true, wait: 0)
      end

      def click
        find(LINK_SELECTOR).click
      end

      def hover
        find(SELECTOR).hover
      end
    end
  end
end
