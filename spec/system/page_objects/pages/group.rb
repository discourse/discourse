# frozen_string_literal: true

module PageObjects
  module Pages
    class Group < PageObjects::Pages::Base
      def visit(group)
        page.visit("/g/#{group.name}")
        self
      end

      def find(selector)
        page.find(".group #{selector}")
      end

      def add_users
        find(".group-members-manage button.group-members-add").click
        self
      end

      def invite_members
        find(".group-members-manage button.group-members-invite").click
        self
      end

      def delete_group
        page.find("[data-test-selector='delete-group-button']").click
        page.find(".dialog-footer .btn-danger").click
      end

      def select_user_and_add(user)
        page.find(
          ".modal-container .user-chooser .multi-select-header .select-kit-header-wrapper",
        ).click
        page.find(".modal-container .user-chooser .filter-input").set(user.username)
        page.find(
          ".modal-container li.email-group-user-chooser-row[data-value='#{user.username}']",
        ).click
        page.find(".modal-container button.add.btn-primary").click
        self
      end

      def click_manage
        page.find(".user-primary-navigation .manage").click
      end

      def click_membership
        page.find(".user-secondary-navigation li", text: "Membership").click
      end

      def click_interaction
        page.find(
          ".user-secondary-navigation li",
          text: I18n.t("js.groups.manage.interaction.title"),
        ).click
      end

      def click_save
        page.find(".group-manage-save").click
      end

      def has_saved?
        page.has_css?(".group-manage-save-button span", text: I18n.t("js.saved"))
      end

      def select_default_notification_level(level)
        selector = ".groups-form-default-notification-level"
        select = level_select(selector)
        if select.is_a?(PageObjects::Components::UiKit::DSelect)
          select.select(level)
        else
          find(selector).click
          page.find(".notifications-tracking-btn[data-level-id='#{level}']").click
        end
      end

      def select_visibility_level(level)
        select_level(".groups-form-visibility-level", level)
      end

      def select_members_visibility_level(level)
        select_level(".groups-form-members-visibility-level", level)
      end

      def has_visibility_level?(level)
        select = level_select(".groups-form-visibility-level")
        return select.has_value?(level) if select.is_a?(PageObjects::Components::UiKit::DSelect)

        select.has_selected_value?(level)
      end

      private

      def select_level(selector, level)
        select = level_select(selector)
        if select.is_a?(PageObjects::Components::UiKit::DSelect)
          select.select(level)
        else
          select.expand
          select.select_row_by_value(level)
        end
      end

      def level_select(selector)
        if page.find(selector).matches_css?(".d-select", wait: 0)
          PageObjects::Components::UiKit::DSelect.at(selector)
        else
          PageObjects::Components::SelectKit.new(selector)
        end
      end
    end
  end
end
