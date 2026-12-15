# frozen_string_literal: true

module PageObjects
  module Pages
    class AdminWebHookEvents < PageObjects::Pages::Base
      def visit(id)
        page.visit("/admin/api/web_hooks/#{id}")
        self
      end

      def filter_by_status(status)
        if SiteSetting.enable_new_select_controls
          return(
            PageObjects::Components::UiKit::DSelect.at(".delivery-status-filters").select_value(
              status,
            )
          )
        end

        status_filter = PageObjects::Components::SelectKit.new(".delivery-status-filters")
        status_filter.expand
        status_filter.select_row_by_value(status)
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
