# frozen_string_literal: true

module PageObjects
  module Components
    class DMenu < PageObjects::Components::Base
      attr_reader :component

      def initialize(trigger_input, identifier = nil)
        if trigger_input.is_a?(Capybara::Node::Element)
          @component = trigger_input
        else
          @component = find(trigger_input)
        end

        @identifier = identifier
      end

      def expand
        raise "DMenu is already expanded" if is_expanded?
        wait_until_closed
        component.click
      end

      def collapse
        raise "DMenu is already collapsed" if is_collapsed?
        component.click
      end

      def is_expanded?
        component["aria-expanded"] == "true"
      end

      def is_collapsed?
        !is_expanded?
      end

      # A closing menu reports collapsed at once but stays on the page, its trigger still
      # `-expanded`, until it is removed. A click before then only joins that close.
      def wait_until_closed
        component.assert_matches_selector(":not(.-expanded)")
        page.assert_no_selector(portal_with_identifier_selector) if @identifier
      end

      def portal_with_identifier_selector
        if @identifier.nil?
          # A menu opened inside a modal dialog renders in the dialog's own outlet.
          ":is(#d-menu-portals, [data-float-outlet]):has(.fk-d-menu)"
        else
          "[data-content][data-identifier=\"#{@identifier}\"]"
        end
      end

      def remove_selected_option(title)
        find(".d-multi-select-trigger__selected-item", text: title).click
      end

      def option(selector, match = nil)
        params = {}
        params[:match] = match if match
        within(portal_with_identifier_selector, visible: false) { find(selector, **params) }
      end

      def has_option?(selector, text = nil)
        params = {}
        params[:text] = text if text
        within(portal_with_identifier_selector) { has_css?(selector, **params) }
      end

      def has_no_option?(selector)
        within(portal_with_identifier_selector) { has_no_css?(selector) }
      end

      def has_value?(value)
        component.has_text?(value)
      end
    end
  end
end
