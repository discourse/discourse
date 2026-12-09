# frozen_string_literal: true

module Documentation
  module Policy
    class SidebarHasRoom < Service::PolicyBase
      def call
        context.category.doc_categories_index.sidebar_sections.count < Index::MAX_SECTIONS
      end

      def reason
        I18n.t("documentation.errors.too_many_sections", max: Index::MAX_SECTIONS)
      end
    end
  end
end
