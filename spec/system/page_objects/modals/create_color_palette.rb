# frozen_string_literal: true

module PageObjects
  module Modals
    class CreateColorPalette < PageObjects::Pages::Base
      def modal
        find(".create-color-palette")
      end

      BASE_PALETTE = ".select-base-palette"

      def select_base(name)
        if find(BASE_PALETTE).matches_css?(".d-select", wait: 0)
          PageObjects::Components::UiKit::DSelect.at(BASE_PALETTE).select_by_name(name)
        else
          PageObjects::Components::SelectKit.new(BASE_PALETTE).select_row_by_name(name)
        end
        self
      end

      def create_button
        within(modal) { find(".btn-primary") }
      end
    end
  end
end
