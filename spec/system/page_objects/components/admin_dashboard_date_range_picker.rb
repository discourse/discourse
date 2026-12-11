# frozen_string_literal: true

module PageObjects
  module Components
    class AdminDashboardDateRangePicker < PageObjects::Components::Base
      SELECTOR = ".d-date-range-picker"

      def open?
        has_css?(SELECTOR)
      end

      def select_preset(label)
        find("#{SELECTOR}__preset", text: label).click
        self
      end

      def pick_day(date)
        find("#{SELECTOR}__day[aria-label='#{format_date(date, "LL")}']:not(.--muted)").click
        self
      end

      # Formats like the client does, with moment.js in the site's locale.
      def format_date(date, format)
        page.evaluate_script(
          "moment(#{Date.parse(date.to_s).iso8601.to_json}).format(#{format.to_json})",
        )
      end

      def apply
        find("#{SELECTOR}__apply").click
        self
      end
    end
  end
end
