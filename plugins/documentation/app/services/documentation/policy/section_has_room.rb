# frozen_string_literal: true

module Documentation
  module Policy
    class SectionHasRoom < Service::PolicyBase
      def call
        context.section.sidebar_links.count < Index::MAX_LINKS_PER_SECTION
      end

      def reason
        I18n.t("documentation.errors.too_many_links", max: Index::MAX_LINKS_PER_SECTION)
      end
    end
  end
end
