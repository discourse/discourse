# frozen_string_literal: true

module PageObjects
  module Pages
    class AdminEmailTemplatesIndex < PageObjects::Pages::Base
      class TemplateRow < PageObjects::Components::Base
        def initialize(selector)
          @selector = selector
          @element = find(selector)
        end

        def edit_button
          @element.find(".admin-email-templates__edit-button")
        end

        def name_cell
          @element.find(".admin-email-templates__name")
        end

        def overridden?
          @element[:class].include?("overridden")
        end
      end

      def visit
        page.visit("/admin/email/templates")
      end

      def template(id)
        TemplateRow.new("tr[data-template-id=\"#{id}\"]")
      end

      def scroll_to_template(id)
        page.scroll_to(template(id).name_cell, align: :center)
      end

      def scroll_position
        page.evaluate_script("Math.round(window.scrollY)")
      end

      def filter_controls
        PageObjects::Components::DFilterControls.new(".d-filter-controls")
      end

      def only_overridden_checkbox
        find("#toggle-overridden")
      end

      def has_exact_count_templates_shown?(count)
        has_css?("tr[data-template-id]", count:)
      end
    end
  end
end
