# frozen_string_literal: true

module PageObjects
  module Modals
    class SidebarEditNavigationModal < PageObjects::Modals::Base
      def closed?
        has_no_css?(".sidebar__edit-navigation-menu__modal")
      end

      def has_right_title?(title)
        has_css?(".sidebar__edit-navigation-menu__modal .d-modal__title-text", text: title)
      end

      def has_focus_on_filter_input?
        has_css?(".sidebar__edit-navigation-menu__filter-input-field:focus")
      end

      def filter(text)
        find(".sidebar__edit-navigation-menu__filter-input-field").fill_in(with: text)
        self
      end

      def click_reset_to_defaults_button
        click_button(I18n.t("js.sidebar.edit_navigation_modal_form.reset_to_defaults"))
        self
      end

      def has_no_reset_to_defaults_button?
        has_no_button?(I18n.t("js.sidebar.edit_navigation_modal_form.reset_to_defaults"))
      end

      def save
        find(".sidebar__edit-navigation-menu__save-button").click
        self
      end

      def deselect_all
        click_button(I18n.t("js.sidebar.edit_navigation_modal_form.deselect_button_text"))
        self
      end

      def filter_by_selected
        select_filter("selected")
      end

      def filter_by_unselected
        select_filter("unselected")
      end

      def filter_by_all
        select_filter("all")
      end

      private

      def select_filter(value)
        selector = ".sidebar__edit-navigation-menu__filter-dropdown:not(.disabled)"
        find("#{selector} .select-kit-header", visible: :all).click
        find("#{selector}.is-expanded .select-kit-row[data-value='#{value}']").click
        find("#{selector} .select-kit-header[data-value='#{value}']", visible: :all)
        self
      end
    end
  end
end
