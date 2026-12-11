# frozen_string_literal: true

module Documentation
  module Action
    # Puts a pile of topics into new "All topics" sections at the bottom of the sidebar, 200 to
    # a section. When one fills up the next is called "All topics (2)", then "All topics (3)"
    # and so on. Titles the sidebar already uses get skipped, ignoring case, so we never end up
    # with two sections the composer's section picker can't tell apart.
    class AddAllTopicsSections < Service::ActionBase
      option :index
      option :topics

      def call
        taken_titles = index.sidebar_sections.pluck(:title).map(&:downcase).to_set
        titles = section_titles.reject { |title| taken_titles.include?(title.downcase) }
        topics.each_slice(Index::MAX_LINKS_PER_SECTION) do |batch|
          index.append_root_section!(titles.next).append_topics!(batch, position: 0)
        end
      end

      private

      def section_titles
        base = I18n.t("documentation.all_topics")
        1.step.lazy.map do |number|
          number == 1 ? base : I18n.t("documentation.numbered_section", title: base, number:)
        end
      end
    end
  end
end
