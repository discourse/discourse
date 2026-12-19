# frozen_string_literal: true

module DiscourseEvents
  module Events
    module PostExtension
      extend ActiveSupport::Concern

      # Used only by trusted automatic Event archival.
      # Does not change post editing or rendering attribution.
      attr_accessor :event_rollover_validation_actor

      prepended do
        has_one :event,
                dependent: :destroy,
                class_name: "DiscourseEvents::Events::Event",
                foreign_key: :id

        has_one :event_zoom_link,
                -> { where(key: DiscourseEvents::Livestream::ProtectedZoomLink::KEY) },
                class_name: "PostDetail",
                autosave: true,
                dependent: :destroy

        validate :valid_event

        before_save(prepend: true) do
          if will_save_change_to_raw? && raw.present? && is_first_post?
            DiscourseEvents::Livestream::ProtectedZoomLink.protect!(self)
          end
        end
      end

      def system_generated_post_length_overhead_for_validation
        transient_overhead = super
        return transient_overhead if transient_overhead.positive?
        return 0 if topic.blank?

        continuation_prefix =
          topic.custom_fields[
            DiscourseEvents::Events::Event::CreateSuccessorTopic::CONTINUATION_PREFIX_TOPIC_CUSTOM_FIELD
          ]
        persisted_overhead =
          topic.custom_fields[
            DiscourseEvents::Events::Event::CreateSuccessorTopic::GENERATED_LENGTH_OVERHEAD_TOPIC_CUSTOM_FIELD
          ].to_i

        return 0 if continuation_prefix.blank? || persisted_overhead <= 0
        return 0 unless raw.to_s.start_with?(continuation_prefix)

        persisted_overhead
      end

      def valid_event
        return unless raw_changed?

        validator =
          DiscourseEvents::Events::Validator.new(
            self,
            authorization_user: event_rollover_validation_actor,
          )
        validator.validate_event
      end
    end
  end
end
