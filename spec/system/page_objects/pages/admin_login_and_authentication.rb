# frozen_string_literal: true

module PageObjects
  module Pages
    class AdminLoginAndAuthentication < PageObjects::Pages::Base
      SECTION = "/admin/features/login-and-security"

      # Today's tab names → [feature, tab] in the admin navigation.
      TABS = {
        "authenticators" => %w[login-and-authentication social-logins],
        "discourseconnect" => %w[login-and-authentication discourseconnect],
        "oauth2" => %w[login-providers oauth2],
        "oidc" => %w[login-providers openid-connect],
      }

      def visit(tab = nil)
        page.visit(tab ? tab_path(tab) : "#{SECTION}/login-and-authentication")
        self
      end

      def click_tab(tab)
        feature, tab_id = TABS.fetch(tab)
        page.visit("#{SECTION}/#{feature}") if !page.current_path.include?("/#{feature}")
        find(".admin-feature-item__tab[data-tab-id='#{tab_id}'] a").click
        expect_page_to_be_active(tab)
        self
      end

      def expect_page_to_be_active(tab)
        expect(page).to have_current_path(tab_path(tab))
      end

      def has_setting?(setting_name)
        has_css?(".row.setting[data-setting=\"#{setting_name}\"]")
      end

      private

      def tab_path(tab)
        "#{SECTION}/#{TABS.fetch(tab).join("/")}"
      end
    end
  end
end
