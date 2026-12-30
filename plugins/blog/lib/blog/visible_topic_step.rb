# frozen_string_literal: true

module ::Blog
  module VisibleTopicStep
    private

    def fetch_topic(params:, guardian:)
      topic = Topic.find_by(id: params.topic_id)
      return if !topic
      return topic if guardian.can_see?(topic)

      topic if guardian.can_edit_blog_topic?(Blog::Publication.for_topic(topic).editable_topic)
    end
  end
end
