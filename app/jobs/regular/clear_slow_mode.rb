# frozen_string_literal: true

module Jobs
  class ClearSlowMode < ::Jobs::TopicTimerBase
    def execute_timer_action(topic_timer, topic)
      topic.update!(slow_mode_seconds: 0)
      topic.topic_slow_mode&.destroy!
      topic_timer.finish!(:completed)

      DB.after_commit do
        MessageBus.publish(
          "/topic/#{topic.id}",
          { reload_topic: true },
          topic.secure_audience_publish_messages,
        )
      end
    end
  end
end
