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

      def initialize(post)
        @post = post
      end

      def validate_event
        extracted_events = Parser.extract_events(@post)

        return if extracted_events.empty?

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
            current_event: @post.event,
            current_status: @post.event&.status || Event.statuses[:standalone],
          )

        if extracted_event.key?(:"registration-form-id") &&
             (extracted_event.key?(:"registration-form") || !attributes.registration_form)
          add_error("unknown_registration_form")
          return
        end

        if extracted_event.key?(:"registration-form") &&
             extracted_event[:"registration-form"] != RegistrationForm::ACCOUNT_ONLY &&
             (
               @post.event&.registration_form_id ||
                 @post.event&.registration_form != attributes.registration_form
             )
          add_error("unknown_registration_form")
          return
        end

        if extracted_event.key?(:"registration-form") ||
             extracted_event.key?(:"registration-form-id")
          error =
            RegistrationForm.definition_error(
              attributes.registration_form,
              allow_account_only:
                extracted_event[:"registration-form"] == RegistrationForm::ACCOUNT_ONLY,
            )
          if error
            add_error(error)
            return
          end
        end

        group_names = attributes.raw_invitees.to_a
        invitees = group_names - [Event::PUBLIC_GROUP]

        if attributes.status == Event.statuses[:private] && invitees.size > Event::MAX_RAW_INVITEES
          add_error("raw_invitees_length", count: Event::MAX_RAW_INVITEES)
          return
        end

        return unless can_invite_groups?(group_names)
        return unless valid_hosts?(extracted_event)
        return unless valid_registration_edit?(extracted_event, attributes)

        if @post.acting_user && @post.event
          if !@post.acting_user.guardian.can_act_on_discourse_post_event?(@post.event)
            add_error("acting_user_not_allowed_to_act_on_this_event")
            return
          end
        else
          if !@post.acting_user.guardian.can_create_discourse_post_event?
            add_error("acting_user_not_allowed_to_create_event")
            return
          end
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

        add_error("invalid_url") if !Parser.valid_url?(extracted_event[:url])
        add_error("invalid_recording_url") if !Parser.valid_web_url?(extracted_event[:recording])
      end

      private

      def add_error(key, **args)
        @post.errors.add(:base, I18n.t("discourse_post_event.errors.models.event.#{key}", **args))
      end

      def valid_registration_edit?(raw, attributes)
        event = @post.event
        return true unless event
        if attributes.registration_form_id == event.registration_form_id &&
             attributes.registration_form == event.registration_form &&
             attributes.registration_notify == event.registration_notify &&
             (
               !event.registration_form && !event.registration_topic_id ||
                 extract_hosts(raw).sort == event.hosts.pluck(:username_lower).sort
             )
          return true
        end
        return true if @post.acting_user&.guardian&.can_export_event_registrations?(event)

        add_error("registration_hosts")
        false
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

          if !group || !@post.acting_user.guardian.can_see_group?(group)
            add_error("invalid_allowed_groups")
            return false
          end

          if !@post.acting_user.guardian.can_see_group_members?(group)
            add_error("acting_user_not_allowed_to_invite_these_groups")
            return false
          end
        end

        true
      end
    end
  end
end
