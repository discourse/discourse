# frozen_string_literal: true

module PageObjects
  module Modals
    class EditTopicTimer < Base
      def select_timer_type(type)
        if find(".timer-type").matches_css?(".d-select", wait: 0)
          PageObjects::Components::UiKit::DSelect.at(".timer-type").select_value(type)
        else
          PageObjects::Components::DNativeSelect.new(".timer-type").select(type)
        end
      end

      def set_relative_time_duration(duration)
        fill_in(class: "relative-time-duration", with: duration)
      end

      INTERVAL_MAP = { "minutes" => "mins" }
      private_constant :INTERVAL_MAP

      def set_relative_time_interval(interval)
        if SiteSetting.enable_new_select_controls
          return(
            PageObjects::Components::UiKit::DSelect.at(".relative-time-intervals").select_value(
              INTERVAL_MAP[interval] || interval,
            )
          )
        end

        select_kit = PageObjects::Components::SelectKit.new(".relative-time-intervals")
        select_kit.expand
        select_kit.select_row_by_value(INTERVAL_MAP[interval] || interval)
      end

      def click_save
        click_button("Set Timer")
      end
    end
  end
end
