# frozen_string_literal: true

module PageObjects
  module Components
    class DFilterControls < PageObjects::Components::Base
      def initialize(component_selector, has_multiple_dropdowns: false)
        @component_selector = component_selector
        @has_multiple_dropdowns = has_multiple_dropdowns
      end

      def component
        find(@component_selector)
      end

      def type_in_search(input)
        component.find(".d-filter-controls__input").set(input)
      end

      def clear_search
        component.find(".d-filter-controls__input").set("")
      end

      def select_dropdown_option(text, dropdown_id: nil)
        selector = dropdown_selector(dropdown_id)
        return d_select(selector).select_name(text) if d_select?(selector)

        component.find(selector).select(text)
      end

      def select_dropdown_value(value, dropdown_id: nil)
        selector = dropdown_selector(dropdown_id)
        return d_select(selector).select_value(value) if d_select?(selector)

        component.find(selector).find("option[value='#{value}']").select_option
      end

      def select_all_dropdown_option(dropdown_id: nil)
        select_dropdown_value("all", dropdown_id:)
      end

      def toggle_dropdown_filters
        component.find(".d-filter-controls__toggle-filters").click
      end

      def has_no_results_reset_button?
        page.has_css?(".d-filter-controls__no-results .d-filter-controls__reset")
      end

      def has_disabled_reset_button?
        component.has_css?(".d-filter-controls__reset:disabled")
      end

      def click_reset_button
        component.find(".d-filter-controls__reset").click
      end

      def click_no_results_reset_button
        page.find(".d-filter-controls__no-results .d-filter-controls__reset").click
      end

      def has_no_no_results_reset_button?
        page.has_no_css?(".d-filter-controls__no-results .d-filter-controls__reset")
      end

      def has_no_results_message?
        page.has_css?(".d-filter-controls__no-results")
      end

      def search_input_value
        component.find(".d-filter-controls__input").value
      end

      def has_dropdown_value?(text, dropdown_id: nil)
        selector = dropdown_selector(dropdown_id)
        return d_select(selector).has_selected_name?(text) if d_select?(selector)

        component.has_css?("#{selector} option:checked", text: text)
      end

      def dropdown_value
        selector = dropdown_selector(nil)
        return component.find(selector)["data-name"] if d_select?(selector)

        component.find("#{selector} option:checked").text
      end

      private

      def dropdown_selector(dropdown_id)
        selector = ".d-filter-controls__dropdown"
        dropdown_id ? "#{selector}#{selector}--#{dropdown_id}" : selector
      end

      def d_select?(selector)
        component.find(selector, match: :first).matches_css?(".d-select", wait: 0)
      end

      def d_select(selector)
        PageObjects::Components::UiKit::DSelect.at("#{@component_selector} #{selector}")
      end
    end
  end
end
