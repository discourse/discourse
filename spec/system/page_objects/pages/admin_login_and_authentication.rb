# frozen_string_literal: true

module PageObjects
  module Pages
    class AdminLoginAndAuthentication < PageObjects::Pages::Base
      SECTION = "/admin/features/login-and-authentication"

      # Today's tab names → [feature, tab] in the admin navigation.
      TABS = {
        "authenticators" => %w[social-login google],
        "discourseconnect" => %w[single-sign-on discourseconnect],
        "oauth2" => %w[single-sign-on oauth2],
        "oidc" => %w[single-sign-on openid-connect],
      }

      def visit(tab = nil)
        page.visit(tab ? tab_path(tab) : "#{SECTION}/sign-up-and-login")
        self
      end

      def click_tab(tab)
        feature, tab_id = TABS.fetch(tab)
        page.visit("#{SECTION}/#{feature}") if !page.current_path.include?("/#{feature}")
        # A feature that is one page has no tabs: it opens on that page.
        find(".d-page-header")
        tab_link = ".admin-feature-item__tab[data-tab-id='#{tab_id}'] a"
        find(tab_link).click if has_css?(tab_link, wait: 0)
        expect_page_to_be_active(tab)
        self
      end

      def expect_page_to_be_active(tab)
        expect(page).to have_current_path(tab_path(tab))
      end

      def has_setting?(setting_name)
        has_css?(PageObjects::Pages::AdminSiteSettings.new.setting_selector(setting_name))
      end

      # A provider turns on with its tab's switch.
      def has_switch?(setting_name)
        has_css?(".admin-feature-tab__bar .admin-feature-toggle[data-setting='#{setting_name}']")
      end

      private

      def tab_path(tab)
        "#{SECTION}/#{TABS.fetch(tab).join("/")}"
      end
    end
  end
end
