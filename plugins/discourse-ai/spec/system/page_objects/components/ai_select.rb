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

      def pick_value(*values)
        open
        values.each do |value|
          @new_controls ? @driver.select_value(value) : @driver.select_row_by_value(value)
        end
        close
      end

      def pick_name(name)
        open
        search(name)
        @new_controls ? @driver.select_name(name) : @driver.select_row_by_name(name)
        close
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
        @driver.has_selected_name?(name)
      end

      def has_selected_value?(value)
        @driver.has_selected_value?(value)
      end

      def has_option_value?(value)
        @driver.has_option_value?(value)
      end

      def has_no_option_value?(value)
        @driver.has_no_option_value?(value)
      end
    end
  end
end
