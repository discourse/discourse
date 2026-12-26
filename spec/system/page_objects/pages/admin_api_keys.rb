# frozen_string_literal: true

module PageObjects
  module Pages
    class AdminApiKeys < PageObjects::Pages::Base
      def visit_page
        page.visit "/admin/api/keys"
        self
      end

      def has_api_key_listed?(name)
        page.has_css?(table_selector, text: name)
      end

      def has_revoked_api_key_listed?(name)
        row_for_description(name).has_css?(
          badge_selector,
          text: I18n.t("admin_js.admin.api_keys.revoked"),
        )
      end

      def has_unrevoked_api_key_listed?(name)
        row_for_description(name).has_no_css?(
          badge_selector,
          text: I18n.t("admin_js.admin.api_keys.revoked"),
        )
      end

      def has_expired_api_key_listed?(name)
        row_for_description(name).has_css?(
          badge_selector,
          text: I18n.t("admin_js.admin.api.expired"),
        )
      end

      def has_no_expired_api_key_listed?(name)
        row_for_description(name).has_no_css?(
          badge_selector,
          text: I18n.t("admin_js.admin.api.expired"),
        )
      end

      def has_no_api_key_listed?(name)
        page.has_no_css?(table_selector, text: name)
      end

      def has_generated_api_key?
        page.has_css?(".generated-api-key")
      end

      def has_no_generated_api_key?
        page.has_no_css?(".generated-api-key")
      end

      def has_copy_button?
        page.has_css?(".generated-api-key__copy-btn")
      end

      def click_copy_key
        page.find(".generated-api-key__copy-btn").click
      end

      def add_api_key(description:)
        page.find(add_action_selector, text: I18n.t("admin_js.admin.api_keys.add")).click

        form = page.find(".form-kit")
        form.find(description_field_selector).fill_in(with: description)
        form.find(".save").click
      end

      def click_continue
        page.find("button", text: I18n.t("admin_js.admin.api_keys.continue")).click
      end

      def click_edit(description)
        row = page.find(row_selector, text: description)
        row.find("button", text: I18n.t("admin_js.admin.api_keys.edit")).click
      end

      def click_revoke
        page.find("button", text: I18n.t("admin_js.admin.api_keys.revoke")).click
      end

      def click_unrevoke
        page.find("button", text: I18n.t("admin_js.admin.api_keys.undo_revoke")).click
      end

      def restore_from_list(description)
        row_for_description(description).find(".fk-d-menu__trigger").click
        click_button(I18n.t("admin_js.admin.api_keys.undo_revoke"))
      end

      def click_delete
        page.find("button", text: I18n.t("admin_js.admin.api_keys.delete")).click
      end

      def edit_description(new_description)
        row =
          page.find(
            ".api-key-show .label-area label",
            exact_text: I18n.t("admin_js.admin.api.description"),
          ).ancestor(".api-key-show > .row")
        row.click_button(I18n.t("admin_js.admin.api_keys.edit"), exact: true)
        row.find(description_field_selector).fill_in(with: new_description)
        row.click_button(I18n.t("admin_js.admin.api_keys.save"), exact: true)
      end

      def click_back
        page.find("a.back-button").click
      end

      def has_warning_banner?
        page.has_css?(".generated-api-key-container .alert.alert-warning")
      end

      def has_scopes_displayed?
        page.has_css?(scopes_table_selector)
      end

      def has_scope?(resource:, action:)
        page.has_css?("#{scopes_table_selector} tr", text: /#{resource}.*#{action}/i)
      end

      private

      def row_for_description(name)
        page.find(".d-table__row .key-description", text: name).ancestor(".d-table__row")
      end

      def table_selector
        ".admin-api_keys__items"
      end

      def row_selector
        ".d-table__row"
      end

      def badge_selector
        ".status-label"
      end

      def header_actions_selector
        ".d-page-subheader__actions"
      end

      # An empty list's call to action replaces the header's add action.
      def add_action_selector
        "#{header_actions_selector} .btn, .admin-config-area-empty-list__cta-button"
      end

      def description_field_selector
        "input[name='description']"
      end

      def scopes_table_selector
        ".scopes-table"
      end
    end
  end
end
