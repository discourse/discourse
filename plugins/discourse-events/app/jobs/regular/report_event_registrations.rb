# frozen_string_literal: true

module Jobs
  class ReportEventRegistrations < ::Jobs::Base
    WITHDRAWN_ACTION = "event_registration_withdrawn"
    WITHDRAWN_UNLINKED_ACTION = "event_registration_withdrawn_unlinked"

    def execute(args)
      DiscourseEvents::Events::Event.transaction do
        event =
          DiscourseEvents::Events::Event
            .visible
            .joins(post: :topic)
            .lock("FOR UPDATE OF discourse_post_event_events")
            .find_by(id: args[:event_id])
        next unless event
        next unless SiteSetting.discourse_events_enabled && SiteSetting.discourse_post_event_enabled
        if !event.registration_notify
          event.registrations.unreported.update_all(report_skipped: true)
        end
        submissions = event.registrations.unreported.order(:id).lock.to_a
        withdrawals = event.registrations.pending_withdrawal.where.not(report_post_id: nil)
        recipient_ids = event.registration_recipient_ids
        topic = event.sync_registration_topic_recipients(recipient_ids)
        next if submissions.empty? && !topic && withdrawals.none?
        next if !topic && recipient_ids.empty?

        topic ||= create_topic(event, recipient_ids)
        submissions.each { |submission| report_submission(topic, submission) }
        withdrawals.order(:id).lock.each { |submission| report_withdrawal(topic, submission) }
        refresh_summary(event, topic)
        if event.registration_summary_pending?
          event.update_column(:registration_summary_pending, false)
        end
      end
    end

    private

    def create_topic(event, recipient_ids)
      post =
        PostCreator.create!(
          Discourse.system_user,
          raw: DiscourseEvents::Events::Registration.summary_body(event),
          archetype: Archetype.private_message,
          target_user_ids: recipient_ids,
          topic_opts: {
            custom_fields: {
              DiscourseEvents::Events::Registration::REPORT_EVENT_FIELD => event.id.to_s,
            },
          },
          title: I18n.t("event_registration.report_title", event: event.post.topic.title),
          skip_validations: true,
        )
      post.custom_fields[DiscourseEvents::Events::Registration::SUMMARY_FIELD] = true
      post.save_custom_fields
      event.update_column(:registration_topic_id, post.topic_id)
      post.topic
    end

    def report_submission(topic, submission)
      post =
        PostCreator.create!(
          Discourse.system_user,
          raw: submission.report_body,
          topic_id: topic.id,
          skip_validations: true,
        )
      link_to_member(post, submission)
      submission.update_column(:report_post_id, post.id)
    end

    def report_withdrawal(topic, submission)
      reply = Post.find_by(id: submission.report_post_id, topic_id: topic.id)
      revise(reply, "#{submission.withdrawn_note}\n\n#{reply.raw}") if reply
      action_code = reply ? WITHDRAWN_ACTION : WITHDRAWN_UNLINKED_ACTION
      action = topic.add_small_action(Discourse.system_user, action_code, submission.username)
      if reply
        PostCustomField.create!(post_id: action.id, name: "action_code_path", value: reply.url)
      end
      link_to_member(action, submission)
      submission.update_column(:withdrawal_post_id, action.id)
    end

    # Lets account erasure find every post that names the member.
    def link_to_member(post, submission)
      PostCustomField.create!(
        post_id: post.id,
        name: DiscourseEvents::Events::Registration::REPORT_USER_FIELD,
        value: submission.user_id.to_s,
        created_at: submission.created_at,
      )
    end

    def refresh_summary(event, topic)
      summary = topic.first_post
      return unless summary&.custom_fields&.[](DiscourseEvents::Events::Registration::SUMMARY_FIELD)
      revise(summary, DiscourseEvents::Events::Registration.summary_body(event))
    end

    def revise(post, raw)
      return if post.raw == raw
      revised =
        post.revise(
          Discourse.system_user,
          { raw: },
          skip_validations: true,
          skip_revision: true,
          bypass_bump: true,
        )
      unless revised
        raise ActiveRecord::RecordNotSaved.new(
                "Could not revise the event registration report",
                post,
              )
      end
    end
  end
end
