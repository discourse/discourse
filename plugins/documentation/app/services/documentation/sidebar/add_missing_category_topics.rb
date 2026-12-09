# frozen_string_literal: true

module Documentation
  module Sidebar
    # Runs when an admin turns a category into a Documentation category and chooses to add its
    # existing topics. It grabs every eligible topic that isn't in the sidebar yet and puts them
    # into "All topics" sections. If they won't fit in the sidebar at all we fail, rather than
    # adding half of them and leaving the admin to work out which ones are missing.
    class AddMissingCategoryTopics
      include Service::Base

      # Activating the index already publishes the category, so that caller turns this off to
      # avoid a second broadcast.
      options { attribute :publish_changes, :boolean, default: true }

      params do
        attribute :category_id, :integer

        validates :category_id, presence: true
      end

      transaction do
        model :category
        policy :can_edit_index, class_name: Policy::CanEditIndex
        policy :visual_index_active, class_name: Policy::VisualIndexActive
        model :index
        model :missing_topics, optional: true
        only_if(:topics_missing) do
          policy :topics_fit_in_sidebar, class_name: Policy::TopicsFitInSidebar
          step :add_all_topics_sections
        end
      end

      only_if(:broadcast_needed) { step :publish_changes }

      private

      def fetch_category(params:)
        ::Category.lock.find_by(id: params.category_id)
      end

      def fetch_index(category:)
        category.doc_categories_index
      end

      # One more than fits, so the policy can tell when there are too many.
      def fetch_missing_topics(category:, index:, guardian:)
        TopicCandidatesQuery
          .new(user: guardian.user, category:, excluded_topic_ids: index.indexed_topic_ids)
          .scope
          .limit(index.free_section_slots * Index::MAX_LINKS_PER_SECTION + 1)
          .to_a
      end

      def topics_missing(missing_topics:)
        missing_topics.present?
      end

      def add_all_topics_sections(index:, missing_topics:)
        Action::AddAllTopicsSections.call(index:, topics: missing_topics)
      end

      def broadcast_needed(missing_topics:, options:)
        missing_topics.present? && options.publish_changes
      end

      def publish_changes(category:)
        Action::PublishSidebarChanges.call(category_ids: [category.id])
      end
    end
  end
end
