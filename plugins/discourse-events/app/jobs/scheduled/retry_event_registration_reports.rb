# frozen_string_literal: true

module Jobs
  class RetryEventRegistrationReports < ::Jobs::Scheduled
    every 10.minutes

    def execute(_args)
      return unless SiteSetting.discourse_events_enabled && SiteSetting.discourse_post_event_enabled

      registrations = DiscourseEvents::Events::Registration
      pending =
        registrations
          .unreported
          .where(created_at: ..5.minutes.ago)
          .or(registrations.pending_withdrawal.where(withdrawn_at: ..5.minutes.ago))
      summaries =
        DiscourseEvents::Events::Event.where(
          registration_summary_pending: true,
          registration_topic_id: Topic.private_messages.select(:id),
        )
      DiscourseEvents::Events::Event
        .visible
        .joins(post: :topic)
        .where(
          "discourse_post_event_events.id IN (? UNION ALL ?)",
          pending.select(:event_id),
          summaries.select(:id),
        )
        .select(:id)
        .find_each { |event| Jobs.enqueue(:report_event_registrations, event_id: event.id) }
    end
  end
end
