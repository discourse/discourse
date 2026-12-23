# frozen_string_literal: true

module PageObjects
  module Components
    class DAccessControlRow < PageObjects::Components::Base
      PERMISSION_MENU_IDENTIFIER = "d-access-control__permission-menu"
      PERMISSION_OPTION_SELECTOR = ".d-access-control__permission-option"

      def initialize(selector)
        @selector = selector
      end

      def permission
        component.find("[data-permission]")["data-permission"]
      end

      def has_permission?(permission)
        component.has_css?("[data-permission='#{permission}']")
      end

      def has_available_permissions?(*permissions)
        menu = open_permission_menu

        within(menu.portal_with_identifier_selector) do
          has_css?(PERMISSION_OPTION_SELECTOR, count: permissions.length) &&
            permissions.all? { |permission| has_css?(permission_option_selector(permission)) }
        end
      end

      def has_available_permission?(permission)
        open_permission_menu.has_option?(permission_option_selector(permission))
      end

      def has_no_available_permission?(permission)
        open_permission_menu.has_no_option?(permission_option_selector(permission))
      end

      def select_permission(permission)
        menu = open_permission_menu
        menu.option(permission_option_selector(permission)).click

        if permission == "remove"
          # Removing the row takes the menu's trigger with it, and focus moves to another row.
          page.assert_no_selector(@selector)
          page.assert_no_selector(menu.portal_with_identifier_selector)
        else
          # The menu hands focus back to its trigger only when it is removed, a frame after the
          # click. Keys typed elsewhere before then would land on the trigger.
          menu.wait_until_closed
        end
      end

      private

      def component
        find(@selector)
      end

      def permission_menu
        PageObjects::Components::DMenu.new(
          component.find(".d-access-control__permission"),
          PERMISSION_MENU_IDENTIFIER,
        )
      end

      def open_permission_menu
        menu = permission_menu
        menu.expand if menu.is_collapsed?
        menu
      end

      def permission_option_selector(permission)
        "#{PERMISSION_OPTION_SELECTOR}[data-permission-id='#{permission}']"
      end
    end
  end
end
