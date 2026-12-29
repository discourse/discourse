# frozen_string_literal: true

module PageObjects
  module Components
    class MobileTabBar < PageObjects::Components::Base
      SELECTOR = ".mobile-tab-bar"

      def click_tab(key)
        find("#{SELECTOR} .mobile-tab-bar__tab[data-key='#{key}']").click
        self
      end

      def open_menu
        find("#{SELECTOR} .mobile-tab-bar__menu").click
        self
      end

      def click_create
        find("#{SELECTOR} .mobile-tab-bar__create").click
        self
      end

      def click_log_in
        find("#{SELECTOR} .mobile-tab-bar__login").click
        self
      end

      def has_named_log_in?
        has_css?("#{SELECTOR} .mobile-tab-bar__login .d-button-label", text: I18n.t("js.log_in"))
      end

      def has_no_sign_up?
        has_no_css?("#{SELECTOR} .mobile-tab-bar__signup")
      end

      def has_no_views?
        has_no_css?("#{SELECTOR} .mobile-tab-bar__views")
      end

      def has_visible_active_filter?(name)
        has_css?("#{SELECTOR} #navigation-bar .nav-item_#{name} a.active") do |link|
          link.evaluate_script(<<~JS)
            (() => {
              const strip = this.closest("#navigation-bar").getBoundingClientRect();
              const bounds = this.getBoundingClientRect();
              return bounds.left >= strip.left - 1 && bounds.right <= strip.right + 1;
            })()
          JS
        end
      end

      def click_create_action(label)
        find(".mobile-tab-bar__create-action", text: label).click
        self
      end

      def has_create_actions?(*labels)
        has_css?(".mobile-tab-bar__create-action", count: labels.size) &&
          all(".mobile-tab-bar__create-action").map(&:text) == labels
      end

      def has_tabs?(*keys)
        all("#{SELECTOR} .mobile-tab-bar__tab").map { |tab| tab["data-key"] } == keys
      end

      def has_active_tab?(key)
        has_css?("#{SELECTOR} .mobile-tab-bar__tab.--active[data-key='#{key}']")
      end

      def has_no_active_tab?
        has_css?(SELECTOR) && has_no_css?("#{SELECTOR} .mobile-tab-bar__tab.--active")
      end

      def visible?
        has_css?(SELECTOR)
      end

      def hidden?
        has_no_css?(SELECTOR)
      end
    end
  end
end
