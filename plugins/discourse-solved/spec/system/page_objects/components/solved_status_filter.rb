# frozen_string_literal: true

module PageObjects
  module Components
    class SolvedStatusFilter < PageObjects::Components::Base
      SELECTOR = ".solved-status-filter"

      def visible?
        has_css?(SELECTOR)
      end

      def filter_solved
        select_status("solved")
      end

      def filter_unsolved
        select_status("unsolved")
      end

      private

      def select_status(status)
        if SiteSetting.enable_new_select_controls
          PageObjects::Components::UiKit::DSelect.at(SELECTOR).select_value(status)
        else
          select_kit.expand
          select_kit.select_row_by_value(status)
        end
        self
      end

      def select_kit
        @select_kit ||= PageObjects::Components::SelectKit.new(SELECTOR)
      end
    end
  end
end
