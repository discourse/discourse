# frozen_string_literal: true

module DiscourseEvents
  module Events
    class Validator
      MAX_LENGTHS = {
        description: Event::MAX_DESCRIPTION_LENGTH,
        url: Event::MAX_URL_LENGTH,
        location: Event::MAX_LOCATION_LENGTH,
        recording: Event::MAX_URL_LENGTH,
      }

      def initialize(post, authorization_user: nil)
        @post = post
        @authorization_user = authorization_user || post.acting_user
      end

      def validate_event
        extracted_events = Parser.extract_events(@post)

        if extracted_events.empty?
          validate_event_removal
          return
        end

        if extracted_events.size > 1
          add_error("only_one_event")
          return
        end

        if !@post.is_first_post?
          add_error("must_be_in_first_post")
          return
        end

        extracted_event = extracted_events.first
        attributes =
          Event::Action::AttributesFromRaw.new(
            raw_event: extracted_event,
            current_status: @post.event&.status || Event.statuses[:standalone],
          )

        group_names = attributes.raw_invitees.to_a
        invitees = group_names - [Event::PUBLIC_GROUP]

        if attributes.status == Event.statuses[:private] && invitees.size > Event::MAX_RAW_INVITEES
          add_error("raw_invitees_length", count: Event::MAX_RAW_INVITEES)
          return
        end

        return unless can_invite_groups?(group_names)
        return unless valid_hosts?(extracted_event)

        if @authorization_user && @post.event
          if !@authorization_user.guardian.can_act_on_discourse_post_event?(@post.event)
            add_error("acting_user_not_allowed_to_act_on_this_event")
            return
          end
        else
          if !@authorization_user.guardian.can_create_discourse_post_event?
            add_error("acting_user_not_allowed_to_create_event")
            return
          end
        end

        if !can_override_recurring_topic_mode?(extracted_event)
          add_error("acting_user_not_allowed_to_override_recurring_topic_mode")
          return
        end

        if !can_reset_recurring_topic_mode_on_successor?(extracted_event)
          add_error("acting_user_not_allowed_to_reset_recurring_topic_mode_on_successor")
          return
        end

        if !can_change_recurring_topic_mode_notification_preference?(extracted_event)
          add_error(
            "acting_user_not_allowed_to_change_recurring_topic_mode_notification_preference",
          )
          return
        end

        if !can_establish_recurrence?(extracted_event, attributes)
          add_error("acting_user_not_allowed_to_establish_recurring_topic")
          return
        end

        if extracted_event[:timezone].present? &&
             ActiveSupport::TimeZone[extracted_event[:timezone]].nil?
          add_error("invalid_timezone", timezone: extracted_event[:timezone])
          return
        end

        starts_at = parse_date { attributes.starts_at }

        if starts_at.nil?
          add_error("start_must_be_present_and_a_valid_date")
          return
        end

        ends_at = parse_date { attributes.ends_at }

        if extracted_event[:end].present? && ends_at.nil?
          add_error("end_must_be_a_valid_date")
          return
        end

        if ends_at && ends_at <= starts_at
          add_error("ends_at_before_starts_at")
          return
        end

        if extracted_event[:name].present? &&
             !(Event::MIN_NAME_LENGTH..Event::MAX_NAME_LENGTH).cover?(extracted_event[:name].length)
          add_error("name.length", minimum: Event::MIN_NAME_LENGTH, maximum: Event::MAX_NAME_LENGTH)
          return
        end

        MAX_LENGTHS.each do |field, maximum|
          if extracted_event[field].present? && extracted_event[field].length > maximum
            add_error("#{field}.length", maximum:)
          end
        end

        # Limits are only enforced on changed values, so events saved before a limit
        # existed (or before it was lowered) can still have their post edited.
        if extracted_event[:"max-attendees"].present?
          max_attendees = extracted_event[:"max-attendees"].to_i
          max_attendees_limit = SiteSetting.discourse_post_event_max_attendees_limit
          over_limit =
            max_attendees > max_attendees_limit && max_attendees != @post.event&.max_attendees

          if max_attendees < 1 || over_limit
            add_error("invalid_max_attendees", maximum: max_attendees_limit)
          end
        end

        if extracted_event[:"recurrence-until"].present? &&
             parse_date { attributes.recurrence_until }.nil?
          add_error("recurrence_until_must_be_a_valid_date")
        end

        if extracted_event[:reminders].present?
          valid_reminders, invalid_reminders =
            extracted_event[:reminders].split(",").partition { |r| Event.valid_reminder?(r) }

          if invalid_reminders.any?
            add_error("invalid_reminders", reminders: invalid_reminders.join(", "))
          end

          # Reminder limits are also only re-evaluated and enforced on changed values.
          if extracted_event[:reminders] != @post.event&.reminders
            reminder_counts = valid_reminders.map { |reminder| Event.reminder_type(reminder) }.tally
            Event::MAX_REMINDERS_PER_TYPE.each do |type, maximum|
              if reminder_counts.fetch(type, 0) > maximum
                add_error("too_many_reminders.#{type.underscore}", count: maximum)
              end
            end
          end
        end

        if extracted_event[:recurrence].present? &&
             !RRuleConfigurator::RECURRENCES.include?(extracted_event[:recurrence].to_s)
          add_error("invalid_recurrence", recurrences: RRuleConfigurator::RECURRENCES.join(", "))
        end

        recurring_topic_mode = extracted_event[:"recurring-topic-mode"]
        if recurring_topic_mode.present? &&
             !DiscourseEvents::Configuration::RecurringTopicMode.valid_value?(recurring_topic_mode)
          modes =
            DiscourseEvents::Configuration::RecurringTopicMode
              .values
              .map { |mode| mode[:value] }
              .join(", ")
          add_error("invalid_recurring_topic_mode", modes:)
        end

        recurring_topic_mode_reset_on_successor =
          extracted_event[:"recurring-topic-mode-reset-on-successor"]

        if recurring_topic_mode_reset_on_successor.present? &&
             !%w[true false].include?(recurring_topic_mode_reset_on_successor)
          add_error("invalid_recurring_topic_mode_reset_on_successor")
        elsif recurring_topic_mode_reset_on_successor == "true" &&
              recurring_topic_mode != "create_next_topic"
          add_error("recurring_topic_mode_reset_requires_create_next_topic")
        end

        recurring_topic_mode_notify_on_site_default_change =
          extracted_event[:"recurring-topic-mode-notify-on-site-default-change"]

        if recurring_topic_mode_notify_on_site_default_change.present? &&
             !%w[true false].include?(recurring_topic_mode_notify_on_site_default_change)
          add_error("invalid_recurring_topic_mode_notify_on_site_default_change")
        elsif recurring_topic_mode_notify_on_site_default_change == "false" &&
              recurring_topic_mode_reset_on_successor != "true"
          add_error("recurring_topic_mode_notification_opt_out_requires_reset_on_successor")
        end

        add_error("invalid_url") if !Parser.valid_url?(extracted_event[:url])
        add_error("invalid_recording_url") if !Parser.valid_web_url?(extracted_event[:recording])
      end

      private

      def validate_event_removal
        return if !SiteSetting.discourse_events_enabled || !@post.persisted? || !@post.acting_user

        event = Event.find_by(id: @post.id)
        return if !event

        event.post = @post
        return if @post.acting_user.guardian.can_act_on_discourse_post_event?(event)

        add_error("acting_user_not_allowed_to_act_on_this_event")
      end

      def add_error(key, **args)
        @post.errors.add(:base, I18n.t("discourse_post_event.errors.models.event.#{key}", **args))
      end

      def can_override_recurring_topic_mode?(event)
        return true if @authorization_user.is_system_user?

        proposed_mode = event[:"recurring-topic-mode"].presence
        existing_mode = @post.event&.recurring_topic_mode.presence

        # Permission is only needed when this specific setting changes.
        return true if proposed_mode == existing_mode

        @authorization_user.guardian.can_override_discourse_post_event_recurring_topic_mode?
      end

      def can_reset_recurring_topic_mode_on_successor?(event)
        return true if @authorization_user.is_system_user?

        proposed_reset = event[:"recurring-topic-mode-reset-on-successor"] == "true"
        existing_reset = @post.event&.recurring_topic_mode_reset_on_successor || false

        # Permission is only needed when this specific setting changes.
        return true if proposed_reset == existing_reset

        @authorization_user.guardian.can_reset_discourse_post_event_recurring_topic_mode_on_successor?
      end

      def can_change_recurring_topic_mode_notification_preference?(event)
        return true if @authorization_user.is_system_user?

        existing = @post.event
        existing_preference =
          (
            if existing&.recurring_topic_mode_notify_on_site_default_change.nil?
              true
            else
              existing.recurring_topic_mode_notify_on_site_default_change
            end
          )

        proposed_preference =
          event[:"recurring-topic-mode-notify-on-site-default-change"] != "false"

        # Ownership only matters when this preference itself changes.
        return true if proposed_preference == existing_preference

        proposed_mode = event[:"recurring-topic-mode"].presence
        existing_mode = existing&.recurring_topic_mode.presence

        # Establishing or changing the override makes this actor the new
        # provenance owner in the same save.
        return true if proposed_mode != existing_mode

        existing&.recurring_topic_mode_overridden_by_id == @authorization_user.id
      end

      def can_establish_recurrence?(event, attributes)
        proposed_recurring_topic_mode =
          event[:"recurring-topic-mode"].presence ||
            SiteSetting.discourse_post_event_recurring_topic_mode

        return true if proposed_recurring_topic_mode != "create_next_topic"
        return true if event[:recurrence].blank?
        return true if @authorization_user.is_system_user?

        existing = @post.event

        if existing&.recurrence.present?
          existing_recurring_topic_mode = existing.effective_recurring_topic_mode

          # Established successor-topic series retain their authorization while
          # active, including while their final occurrence awaits completion.
          # Switching an existing reuse-topic series to successor topics is a
          # new authorization boundary and must be checked below.
          if existing_recurring_topic_mode == "create_next_topic" &&
               (!existing.expired? || existing.event_dates.pending.exists?)
            return true
          end

          # Editing historical content must not require topic-create
          # permission, but changing a completed series' schedule or changing
          # it from reuse-topic to successor-topic behaviour does.
          proposed_start = parse_date { attributes.starts_at }
          proposed_end = parse_date { attributes.ends_at }
          proposed_until = parse_date { attributes.recurrence_until }

          if existing_recurring_topic_mode == proposed_recurring_topic_mode &&
               existing.recurrence == event[:recurrence] &&
               existing.original_starts_at == proposed_start &&
               existing.original_ends_at == proposed_end &&
               existing.recurrence_until == proposed_until &&
               existing.timezone == event[:timezone] &&
               existing.all_day == (event[:"all-day"] == "true") &&
               existing.show_local_time == (event[:"show-local-time"] == "true")
            return true
          end
        end

        topic = @post.topic
        return true if topic&.archetype != Archetype.default || topic.shared_draft?

        @authorization_user.guardian.can_create_topic_on_category?(topic.category)
      end

      def valid_hosts?(event)
        usernames = extract_hosts(event)
        return true if usernames.empty?

        if usernames.length > Event::MAX_HOSTS
          add_error("too_many_hosts", count: Event::MAX_HOSTS)
          return false
        end

        hosts = User.human_users.where(username_lower: usernames).to_a
        if hosts.length != usernames.length
          add_error("invalid_hosts")
          return false
        end

        # Only newly added hosts are held to the eligibility bar, so an event
        # keeps hosts that were valid when they were named.
        existing_ids = @post.event ? @post.event.host_user_ids : []
        added = hosts.reject { |host| existing_ids.include?(host.id) }
        return true if added.empty?

        return true if added.all? { |host| eligible_host?(host) }

        add_error("invalid_hosts")
        false
      end

      def eligible_host?(host)
        return false if !host.active? || host.suspended?

        category = @post.topic&.category
        return true if category.blank?

        host.guardian.can_see_category?(category)
      end

      def extract_hosts(event)
        event[:hosts]
          .to_s
          .split(",")
          .map { |username| username.strip.downcase }
          .reject(&:blank?)
          .uniq
      end

      def parse_date
        yield
      rescue StandardError
        nil
      end

      def can_invite_groups?(group_names)
        group_names.each do |group_name|
          group =
            begin
              Group.lookup_group(group_name.to_sym)
            rescue ArgumentError
              nil
            end

          if !group || !@authorization_user.guardian.can_see_group?(group)
            add_error("invalid_allowed_groups")
            return false
          end

          if !@authorization_user.guardian.can_see_group_members?(group)
            add_error("acting_user_not_allowed_to_invite_these_groups")
            return false
          end
        end

        true
      end
    end
  end
end
