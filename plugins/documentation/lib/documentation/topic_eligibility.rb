# frozen_string_literal: true

module Documentation
  module TopicEligibility
    def self.categories(category_id)
      ::Category.where(id: category_id).or(::Category.where(read_restricted: false))
    end

    def self.visible_topics(category_id, guardian)
      ::Topic
        .secured(guardian)
        .where(
          category_id: categories(category_id).select(:id),
          visible: true,
          archetype: Archetype.default,
        )
        .where.not(id: ::SharedDraft.select(:topic_id))
    end

    # Sidebar structures are shared without a per-reader guardian.
    def self.allowed?(topic, category_id:)
      !topic.private_message? && !topic.shared_draft &&
        (topic.category_id == category_id || topic.category&.read_restricted? == false)
    end
  end
end
