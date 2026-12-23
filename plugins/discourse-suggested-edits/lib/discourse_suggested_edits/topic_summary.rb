# frozen_string_literal: true

module DiscourseSuggestedEdits
  # What a topic page shows about the suggestions for its first post.
  class TopicSummary
    attr_reader :message_bus_last_id, :pending_count, :own_pending_id

    def initialize(topic_view)
      guardian = topic_view.guardian
      post = topic_view.topic.first_post
      return if guardian.anonymous? || post.blank?

      # Read before the suggestions, so that no change can fall in between.
      @message_bus_last_id = MessageBus.last_id(Publisher.channel(topic_view.topic))

      suggestions = SuggestedEdit.pending.where(post_id: post.id)
      @pending_count = suggestions.count if guardian.can_review_suggested_edits_for_post?(post)
      @own_pending_id = suggestions.where(user_id: guardian.user.id).pick(:id)
    end

    def available?
      !message_bus_last_id.nil?
    end
  end
end
