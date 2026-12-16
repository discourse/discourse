# frozen_string_literal: true

module ::Documentation
  module Initializers
    class HandleTopicChanges < Initializer
      def apply
        plugin.on(:topic_trashed) { |topic| handle_topic_trashed(topic) }
      end

      private

      def handle_topic_trashed(topic)
        index = Documentation::Index.find_by(index_topic_id: topic.id)
        return if !index

        category = index.category
        return if !category

        Documentation::CategoryIndexManager.call(
          params: {
            category_id: category.id,
            topic_id: nil,
          },
          options: {
            expected_index_topic_id: topic.id,
          },
        )
      end
    end
  end
end
