# frozen_string_literal: true

module PageObjects
  module Modals
    class BulkUserSuspendConfirmation < Base
      MODAL_SELECTOR = ".bulk-user-suspend-confirmation"

      def wait_for_progress_subscription
        # The first poll starts at the latest message and skips any progress already published.
        page.driver.with_playwright_page do |playwright_page|
          playwright_page.wait_for_function(
            "() => MessageBus.callbacks.some((callback) => callback.channel === '/bulk-user-suspend' && callback.last_id >= 0)",
            timeout: Capybara.default_max_wait_time * 1000,
          ).dispose
        end
      end

      def confirm
        confirm_button.click
      end

      def confirm_button
        within(modal) { find(".btn.confirm-suspend") }
      end

      def has_confirm_button_disabled?
        within(modal) { has_css?(".btn.confirm-suspend[disabled]") }
      end

      def has_confirm_button_enabled?
        within(modal) do
          has_no_css?(".btn.confirm-suspend[disabled]") && has_css?(".btn.confirm-suspend")
        end
      end

      def set_future_date(date)
        if SiteSetting.enable_new_select_controls
          return(
            PageObjects::Components::UiKit::DSelect.at(".future-date-input .d-select").select_value(
              date,
            )
          )
        end

        select = PageObjects::Components::SelectKit.new(".future-date-input details")
        select.expand
        select.select_row_by_value(date)
      end

      def fill_in_reason(reason)
        find("input.suspend-reason").fill_in(with: reason)
      end

      def has_successful_log_entry_for_user?(user:, position:, total:)
        within(modal) do
          has_css?(
            ".bulk-user-suspend-confirmation__progress-line.-success",
            text:
              I18n.t(
                "admin_js.admin.users.bulk_actions.suspend.confirmation_modal.user_suspend_succeeded",
                position:,
                total:,
                username: user.username,
              ),
          )
        end
      end

      def has_no_error_log_entries?
        within(modal) { has_no_css?(".bulk-user-suspend-confirmation__progress-line.-error") }
      end

      private

      def modal
        find(MODAL_SELECTOR)
      end
    end
  end
end
