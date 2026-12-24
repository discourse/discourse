# frozen_string_literal: true

module PageObjects
  module Pages
    class AdminWebHookEvents < PageObjects::Pages::Base
      def visit(id)
        page.visit("/admin/api/web_hooks/#{id}")
        self
      end

      def filter_by_status(status)
        PageObjects::Components::DFilterControls.new(
          ".web-hook-events-listing",
        ).select_dropdown_value(status)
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
