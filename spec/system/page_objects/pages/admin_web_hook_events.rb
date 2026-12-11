# frozen_string_literal: true

module PageObjects
  module Pages
    class AdminWebHookEvents < PageObjects::Pages::Base
      def visit(id)
        page.visit("/admin/api/web_hooks/#{id}")
        self
      end

      def click_filter_all
        find(
          ".select-kit-header",
          text: I18n.t("admin_js.admin.web_hooks.events.filter_status.all"),
        ).click
      end

      def open_filter(current_option)
        find(".select-kit-header", text: current_option).click
      end

      def click_filter_delivered
        find(
          ".select-kit-row",
          text: I18n.t("admin_js.admin.web_hooks.events.filter_status.successful"),
        ).click
      end

      def click_filter_failed
        find(
          ".select-kit-row",
          text: I18n.t("admin_js.admin.web_hooks.events.filter_status.failed"),
        ).click
      end

      def has_web_hook_event?(id)
        page.has_css?("li .event-id", text: id)
      end

      def has_no_web_hook_event?(id)
        page.has_no_css?("li .event-id", text: id)
      end
    end
  end
end
