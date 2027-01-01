# frozen_string_literal: true

module Jobs
  class DiscoursePostEventEventStarted < ::Jobs::Base
    sidekiq_options retry: false

    def execute(args)
      raise Discourse::InvalidParameters.new(:event_id) if args[:event_id].blank?
      event = DiscourseEvents::Events::Event.find(args[:event_id])
      MessageBus.publish(
        "/topic/#{event.post.topic_id}",
        { reload_topic: true, refresh_stream: true },
        to: event.post.topic.audience,
      )
      DiscourseEvent.trigger(:discourse_post_event_event_started, event)
    end
  end
end
