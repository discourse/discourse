# frozen_string_literal: true

module PageObjects
  module Pages
    class AdminStaffActionLogs < PageObjects::Pages::Base
      def visit
        page.visit "admin/logs/staff_action_logs"
        self
      end

      def log_row_selector(user_history)
        ".staff-logs tr[data-user-history-id='#{user_history.id}']"
      end

      def log_row(user_history)
        find(log_row_selector(user_history))
      end

      def has_log_row?(user_history)
        has_css?(log_row_selector(user_history))
      end

      def has_no_log_row?(user_history)
        has_no_css?(log_row_selector(user_history))
      end

      def has_logs_within_viewport?
        has_css?(".staff-logs") { |table| table.evaluate_script(<<~JS) }
          (() => {
            const bounds = this.getBoundingClientRect();
            return bounds.left >= 0 && bounds.right <= window.innerWidth &&
              this.scrollWidth <= this.clientWidth;
          })()
        JS
      end

      def has_no_injected_detail_element?(user_history)
        has_no_css?("#{log_row_selector(user_history)} .details img[onerror]")
      end

      def has_details_text?(user_history, text)
        has_css?("#{log_row_selector(user_history)} .details", text: text)
      end

      def show_details(user_history)
        log_row(user_history).click_button(I18n.t("admin_js.admin.logs.staff_actions.show"))
      end

      def filters
        PageObjects::Components::DFilterControls.new("#main-outlet")
      end

      def filter_by_action(action)
        filters.select_dropdown_option(action_name(action))
      end

      def has_action_filter?(action)
        filters.has_dropdown_value?(action_name(action))
      end

      def clear_filter
        filters.click_reset_button
      end

      def filter_by_staff_user(user)
        find(".staff-logs .staff-user button", text: user.username, match: :first).click
      end

      def has_staff_user_filter?(user)
        has_button?(staff_user_filter_label(user))
      end

      def clear_staff_user_filter(user)
        click_button(staff_user_filter_label(user))
      end

      def click_export_button
        find(".export-staff-action-logs").click
      end

      def select_dates(from, to)
        find(".db-date-range__trigger").click
        PageObjects::Components::AdminDashboardDateRangePicker.new.pick_day(from).pick_day(to).apply
      end

      private

      def action_name(action)
        I18n.t("admin_js.admin.logs.staff_actions.actions.#{action}")
      end

      def staff_user_filter_label(user)
        I18n.t(
          "admin_js.admin.logs.staff_actions.active_filter",
          label: I18n.t("admin_js.admin.logs.staff_actions.staff_user"),
          value: user.username,
        )
      end
    end
  end
end
