# frozen_string_literal: true

module PageObjects
  module Components
    # TODO (select-kit-replacement-cleanup): Drop the old menu after rollout.
    class LanguageSwitcher < PageObjects::Components::Base
      LIST_SELECTOR = ".language-switcher-content"

      def self.selector
        if SiteSetting.enable_new_select_controls
          ".language-switcher-trigger"
        else
          "button[data-identifier='language-switcher']"
        end
      end

      def visible?
        page.has_css?(self.class.selector)
      end

      def not_visible?
        page.has_no_css?(self.class.selector)
      end

      def open
        if SiteSetting.enable_new_select_controls
          select.open
        else
          menu.expand
        end
        self
      end

      def close
        if SiteSetting.enable_new_select_controls
          select.close
        else
          menu.collapse
        end
        self
      end

      def has_language?(locale)
        page.has_css?(language_selector(locale))
      end

      def has_no_language?(locale)
        page.has_no_css?(language_selector(locale))
      end

      # The picked language, in the open list.
      def has_current_language?(locale)
        selected = SiteSetting.enable_new_select_controls ? "[aria-selected='true']" : ".--selected"

        page.has_css?("#{language_selector(locale)}#{selected}") &&
          page.has_css?("#{LIST_SELECTOR} #{selected}", count: 1)
      end

      def select_language(locale)
        if SiteSetting.enable_new_select_controls
          select.select_value(locale)
        else
          menu.expand
          page.find(language_selector(locale)).click
        end
      end

      private

      def language_selector(locale)
        attribute = SiteSetting.enable_new_select_controls ? "data-value" : "data-menu-option-id"
        "#{LIST_SELECTOR} [#{attribute}='#{locale}']"
      end

      def select
        UiKit::DSelect.at(self.class.selector)
      end

      def menu
        PageObjects::Components::DMenu.new(self.class.selector)
      end
    end
  end
end
