# frozen_string_literal: true

module Documentation
  module Policy
    class TopicsFitInSidebar < Service::PolicyBase
      def call
        context.missing_topics.size <=
          context.index.free_section_slots * Index::MAX_LINKS_PER_SECTION
      end

      def reason
        I18n.t("documentation.errors.too_many_sections", max: Index::MAX_SECTIONS)
      end
    end
  end
end
