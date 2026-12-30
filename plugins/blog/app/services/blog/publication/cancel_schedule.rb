# frozen_string_literal: true

class Blog::Publication::CancelSchedule
  include Service::Base
  include Blog::VisibleTopicStep

  params do
    attribute :topic_id, :integer

    validates :topic_id, presence: true
  end

  model :topic

  transaction do
    model :publication, :lock_publication
    policy :can_publish_article
    step :clear_schedule
  end

  private

  def lock_publication(topic:)
    Blog::Publication.lock_existing_for_topic(topic)
  end

  def can_publish_article(guardian:, publication:)
    guardian.can_publish_blog_topic?(publication.editable_topic)
  end

  def clear_schedule(publication:)
    publication.clear_schedule!
  end
end
