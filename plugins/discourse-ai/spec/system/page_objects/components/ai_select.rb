# frozen_string_literal: true

module PageObjects
  module Components
    # Drives a select with the new select controls on or off.
    # TODO (select-kit-replacement-cleanup): Use `UiKit::DSelect` directly after rollout.
    class AiSelect < PageObjects::Components::Base
      # The select inside a container.
      def self.within(container)
        new("#{container} #{SiteSetting.enable_new_select_controls ? ".d-select" : ".select-kit"}")
      end

      # @param root [String] a CSS selector for the select itself.
      def initialize(root)
        @root = root
        @new_controls = SiteSetting.enable_new_select_controls
        @driver = @new_controls ? UiKit::DSelect.at(root) : SelectKit.new(root)
      end

      def open
        @new_controls ? @driver.open : @driver.expand
        self
      end

      def close
        @new_controls ? @driver.close : @driver.collapse
        self
      end

      def search(text)
        @driver.search(text)
        self
      end

      def pick_value(*values, search: nil)
        open
        self.search(search) if search
        values.each do |value|
          @new_controls ? @driver.select(value) : @driver.select_row_by_value(value)
        end
        close_after_pick
      end

      def pick_name(name)
        open
        # A short old list has no search field.
        search(name) if @new_controls || has_css?("#{@root} .filter-input", wait: 0)
        @new_controls ? @driver.select_by_name(name) : @driver.select_row_by_name(name)
        close_after_pick
      end

      def clear_choices
        if @new_controls
          @driver.value.to_s.split(",").each { |value| @driver.remove(value) }
        else
          open
          @driver.clear
        end
        close
      end

      def disabled?
        has_css?(@new_controls ? "#{@root}.--disabled" : "#{@root}.is-disabled")
      end

      def has_selected_name?(name)
        @new_controls ? @driver.has_name?(name) : @driver.has_selected_name?(name)
      end

      def has_selected_value?(value)
        @new_controls ? @driver.has_value?(value) : @driver.has_selected_value?(value)
      end

      def pick_none
        open
        @new_controls ? @driver.clear : @driver.select_row_by_index(0)
      end

      def value
        @driver.value
      end

      def has_option_name?(name)
        @driver.has_option_name?(name)
      end

      def has_no_option_name?(name)
        @driver.has_no_option_name?(name)
      end

      def has_option_value?(value)
        @new_controls ? @driver.has_option?(value) : @driver.has_option_value?(value)
      end

      def has_no_option_value?(value)
        @new_controls ? @driver.has_no_option?(value) : @driver.has_no_option_value?(value)
      end

      private

      # An old single select closes on its own, and then can't be closed again.
      def close_after_pick
        close if @new_controls || has_css?("#{@root}.multi-select", wait: 0)
      end
    end
  end
end
