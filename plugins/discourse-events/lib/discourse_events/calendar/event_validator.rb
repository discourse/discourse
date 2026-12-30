# frozen_string_literal: true

module DiscourseEvents
  module Calendar
    class EventValidator
      def initialize(post, doc)
        @post = post
        @doc = doc
        @first_post = post.topic.first_post
      end

      def validate_event
        dates_count = @doc.css("span.discourse-local-date").count
        calendar_type = @first_post.custom_fields[DiscourseEvents::CALENDAR_CUSTOM_FIELD]

        if @post.whisper? && dates_count > 0
          @post.errors.add(:base, I18n.t("discourse_events.whisper_not_allowed"))
          return false
        end

        if calendar_type == "dynamic" && dates_count > 2
          @post.errors.add(:base, I18n.t("discourse_events.more_than_two_dates"))
          return false
        end

        return false if calendar_type == "static" && dates_count > 0

        dates_count > 0
      end
    end
  end
end
