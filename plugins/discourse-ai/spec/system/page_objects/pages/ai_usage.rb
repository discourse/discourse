# frozen_string_literal: true

module PageObjects
  module Pages
    class AiUsage < PageObjects::Pages::Base
      def visit(query: nil)
        path = "/admin/plugins/discourse-ai/ai-usage"
        path = "#{path}?#{query}" if query

        page.visit path
      end

      def has_usage_content?
        page.has_css?(".ai-usage")
      end

      def has_loading_spinner?
        page.has_css?(".conditional-loading-spinner .spinner")
      end

      def wait_for_data_load
        # Wait for loading spinner to disappear
        expect(page).not_to have_css(".conditional-loading-spinner .spinner", wait: 10)
      end

      def has_summary_data?
        page.has_css?(".ai-usage__summary .d-stat-tiles")
      end

      def has_features_total_row?
        page.has_css?(".ai-usage__features-table .ai-usage__total-row")
      end

      def has_models_total_row?
        page.has_css?(".ai-usage__models-table .ai-usage__total-row")
      end

      def has_users_total_row?
        page.has_css?(".ai-usage__users-table .ai-usage__total-row")
      end

      def has_workflows_table?
        page.has_css?(".ai-usage__workflows-table")
      end

      def has_no_workflows_table?
        page.has_no_css?(".ai-usage__workflows-table")
      end

      def has_workflow_usage?(workflow, requests:, tokens:)
        page.has_css?(
          ".ai-usage__workflows-row",
          text: /#{Regexp.escape(workflow.name)}.*#{requests}.*#{tokens}/m,
        ) &&
          page.has_css?(
            ".ai-usage__workflows-row a[href='/admin/plugins/discourse-workflows/workflows/#{workflow.id}']",
            text: workflow.name,
          )
      end

      def model_selector
        PageObjects::Components::AiSelect.new(".ai-usage__model-selector")
      end

      def feature_selector
        PageObjects::Components::AiSelect.new(".ai-usage__feature-selector")
      end

      def has_selected_period?(period)
        page.has_css?(".db-date-range__trigger", text: period_label(period))
      end

      def has_query_param?(name, value)
        page.has_current_path?(query_param_pattern(name, value), url: true)
      end

      def has_no_query_param?(name, value)
        page.has_no_current_path?(query_param_pattern(name, value), url: true)
      end

      def reload
        page.refresh
      end

      def select_period(period)
        find(".db-date-range__trigger").click
        PageObjects::Components::AdminDashboardDateRangePicker.new.select_preset(
          period_label(period),
        )

        self
      end

      private

      def query_param_pattern(name, value)
        /[?&]#{Regexp.escape(name)}=#{Regexp.escape(ERB::Util.url_encode(value.to_s))}(?:&|$)/
      end

      def period_label(period)
        case period
        when :day
          I18n.t("js.discourse_ai.usage.periods.last_day")
        when :week
          I18n.t("js.date_range_picker.presets.last_7_days")
        when :month
          I18n.t("js.date_range_picker.presets.last_30_days")
        end
      end
    end
  end
end
