# frozen_string_literal: true

module PageObjects
  module Modals
    class DiffModal < PageObjects::Modals::Base
      def visible?
        page.has_css?(".composer-ai-helper-modal", wait: 5)
      end

      def confirm_changes
        find(".composer-ai-helper-modal button.confirm:enabled", wait: 5).click
        expect(page).to have_no_css(".composer-ai-helper-modal")
      end

      def discard_changes
        find(".d-modal__footer button.discard", wait: 5).click
      end

      def old_value
        find(".composer-ai-helper-modal__old-value").text
      end

      def new_value
        find(".composer-ai-helper-modal__new-value").text
      end

      def has_diff?(old_value, new_value)
        has_css?(".inline-diff ins", text: new_value) &&
          has_css?(".inline-diff del", text: old_value)
      end

      def has_confirm_button_focused?
        page.has_css?(".d-modal__footer button.confirm:focus", wait: 5)
      end
    end
  end
end
