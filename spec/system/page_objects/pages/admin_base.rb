# frozen_string_literal: true

module PageObjects
  module Pages
    class AdminBase < Base
      def click_tab(tab_id)
        find("#{feature_tab(tab_id)} a").click
      end

      def has_active_tab?(tab_id)
        has_css?("#{feature_tab(tab_id)} a.active")
      end

      delegate(:has_tabs?, to: :header)

      def header
        Components::DPageHeader.new
      end

      private

      def feature_tab(tab_id)
        ".admin-feature-item__tab[data-tab-id='#{tab_id}']"
      end
    end
  end
end
