# frozen_string_literal: true

module DiscourseEvents
  module Events
    class DestroyEvent
      include Service::Base

      params do
        attribute :event_id, :integer

        validates :event_id, presence: true
      end

      transaction do
        model :event
        policy :can_act_on_event
        model :webhook_payload, :build_webhook_payload
        step :destroy_event
      end

      step :publish_event_update
      step :enqueue_destroyed_webhooks

      private

      def fetch_event(params:)
        Event.includes(:image_upload).lock.find_by(id: params.event_id)
      end

      def can_act_on_event(guardian:, event:)
        guardian.can_act_on_discourse_post_event?(event) &&
          guardian.can_remove_event_registrations?(event)
      end

      def publish_event_update(event:)
        event.publish_update!
      end

      def build_webhook_payload(event:)
        WebHook.build_calendar_event_payload(event)
      end

      def destroy_event(event:)
        event.destroy!
      end

      def enqueue_destroyed_webhooks(event:, webhook_payload:)
        WebHook.enqueue_calendar_event_hooks(:calendar_event_destroyed, event, webhook_payload)
      end
    end
  end
end
