# frozen_string_literal: true

module PageObjects
  module Components
    class DocComposerSectionChooser < SelectKit
      def initialize
        super(".composer-fields .doc-composer-placement__chooser")
      end

      def has_create_option?(title)
        component.has_text?(I18n.t("js.select_kit.create", content: title))
      end

      def has_no_results?
        component.has_css?(".no-content")
      end

      def has_subsection?(title, under:)
        has_css?("#{context} .doc-composer-placement__parent", exact_text: under) &&
          has_css?("#{context} .doc-composer-placement__subsection", exact_text: title)
      end

      def has_displayed_selection?(title)
        has_css?("#{context} summary .name", exact_text: title)
      end
    end
  end
end
