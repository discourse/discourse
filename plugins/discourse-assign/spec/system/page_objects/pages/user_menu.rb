# frozen_string_literal: true

module PageObjects
  module Components
    class UserMenu < PageObjects::Components::Base
      def click_assignments_tab
        click_link("user-menu-button-assign-list")
        has_css?("#quick-access-assign-list")
        self
      end

      def has_assignments_in_order?(assignments)
        panel = "#quick-access-assign-list"
        expect(page).to have_css(
          "#{panel} .notification.assigned .item-description",
          count: assignments.size,
        )

        assignments.each_with_index do |title, index|
          expect(page).to have_css(
            "#{panel} li:nth-child(#{index + 1} of .notification.assigned) .item-description",
            exact_text: title,
          )
        end
      end
    end
  end
end
