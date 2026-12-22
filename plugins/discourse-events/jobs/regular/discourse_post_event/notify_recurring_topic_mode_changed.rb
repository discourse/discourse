# frozen_string_literal: true

module Jobs
  class DiscoursePostEventNotifyRecurringTopicModeChanged < ::Jobs::Base
    sidekiq_options retry: false

    def execute(args)
      previous_value = args[:previous_value]
      new_value = args[:new_value]

      return if previous_value.blank? || new_value.blank? || previous_value == new_value

      # Jobs may run before MessageBus refreshes the process-local site settings.
      SiteSetting.refresh!(refresh_theme_site_settings: false, clear_caches: false)

      return unless SiteSetting.discourse_events_enabled
      return unless SiteSetting.discourse_post_event_enabled
      return unless SiteSetting.discourse_post_event_recurring_topic_mode == new_value

      recipients = {}

      events =
        DiscourseEvents::Events::Event
          .visible
          .where(recurring_topic_mode: previous_value)
          .where.not(recurrence: nil)
          .where.not(recurrence: "")
          .includes(:recurring_topic_mode_overridden_by, post: %i[user topic])

      events.find_each do |event|
        post = event.post
        next if post.blank? || post.topic.blank?

        # The original author is notified independently of the override
        # owner's personal notification preference.
        add_recipient(recipients, post.user, event)

        if event.recurring_topic_mode_notify_on_site_default_change != false
          add_recipient(recipients, event.recurring_topic_mode_overridden_by, event)
        end
      end

      recipients.each_value do |recipient|
        event_links = recipient[:events].map { |event| "- #{event.post.full_url}" }.join("\n")

        SystemMessage.create_from_system_user(
          recipient[:user],
          :discourse_post_event_recurring_topic_mode_changed,
          events: event_links,
        )
      end
    end

    private

    def add_recipient(recipients, user, event)
      return unless eligible_recipient?(user, event.post)

      recipient = recipients[user.id] ||= { user: user, events: [] }

      unless recipient[:events].any? { |existing| existing.id == event.id }
        recipient[:events] << event
      end
    end

    def eligible_recipient?(user, post)
      return false if user.blank? || !user.active? || !user.human? || user.staged?

      user.guardian.can_see?(post)
    end
  end
end
