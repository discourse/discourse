# frozen_string_literal: true

module DiscourseEvents
  module Events
    # Coerces the parsed event hash into the attributes accepted by Event#update_with_params!.
    class Event::Action::AttributesFromRaw < Service::ActionBase
      option :raw_event
      option :current_status
      option :current_event, default: -> { nil }

      def call
        {
          name: raw_event[:name],
          original_starts_at: starts_at,
          original_ends_at: ends_at,
          url: raw_event[:url],
          description: raw_event[:description],
          location: raw_event[:location],
          recurrence: raw_event[:recurrence],
          recurrence_until:,
          timezone: raw_event[:timezone],
          show_local_time: raw_event[:"show-local-time"] == "true",
          status:,
          reminders: raw_event[:reminders],
          raw_invitees:,
          minimal: raw_event[:minimal],
          closed: raw_event[:closed] || false,
          chat_enabled: raw_event[:"chat-enabled"]&.downcase == "true",
          livestream: is_livestream,
          allow_anonymous_livestream:
            is_livestream && raw_event[:"allow-anonymous-livestream"]&.downcase == "true",
          recording_url: raw_event[:recording],
          max_attendees: raw_event[:"max-attendees"]&.to_i,
          all_day: all_day?,
          custom_fields: custom_fields,
          host_user_ids: host_user_ids,
          registration_form:,
          registration_form_id:,
          registration_notify:,
        }
      end

      def registration_form_id
        id = raw_event[:"registration-form-id"]
        id.to_i if id&.match?(/\A[1-9]\d{0,17}\z/)
      end

      def registration_form
        if raw_event.key?(:"registration-form-id")
          return unless registration_form_id
          if current_event&.registration_form_id == registration_form_id
            return current_event.registration_form
          end
          return RegistrationForm.find_by(id: registration_form_id)&.definition
        end
        encoded = raw_event[:"registration-form"]
        if encoded == RegistrationForm::ACCOUNT_ONLY
          snapshot = current_event&.registration_form
          return snapshot if snapshot&.dig("builtin") == RegistrationForm::ACCOUNT_ONLY
          return RegistrationForm.account_only_definition
        end
        return if encoded.nil?
        return false if encoded.bytesize > 100_000

        JSON.parse(URI::DEFAULT_PARSER.unescape(encoded))
      rescue JSON::ParserError
        false
      end

      def registration_notify
        raw_event[:"registration-notify"]&.downcase != "false"
      end

      def is_livestream
        raw_event[:livestream]&.downcase == "true"
      end

      def starts_at
        return timezone.parse(raw_event[:start]) unless all_day?
        all_day_date(raw_event[:start])
      end

      def ends_at
        return parse_in_zone(raw_event[:end]) unless all_day?
        raw_event[:end] ? all_day_date(raw_event[:end]).end_of_day : nil
      end

      def recurrence_until
        parse_in_zone(raw_event[:"recurrence-until"])
      end

      def status
        Event.resolve_status(raw_event[:status], current_status)
      end

      def raw_invitees
        raw_event[:"allowed-groups"]&.split(",")
      end

      private

      # Unknown usernames are dropped rather than rejected here; the validator
      # is what refuses the post. An absent attribute clears the hosts, so that
      # removing it from the raw removes them too.
      def host_user_ids
        usernames = raw_event[:hosts].to_s.split(",").map { |name| name.strip.downcase }
        usernames.reject!(&:blank?)
        usernames.uniq!
        return [] if usernames.empty?

        by_username =
          User.human_users.where(username_lower: usernames).pluck(:username_lower, :id).to_h
        usernames.filter_map { |username| by_username[username] }
      end

      def all_day?
        raw_event[:"all-day"] == "true"
      end

      def timezone
        ActiveSupport::TimeZone[raw_event[:timezone].presence || Event::DEFAULT_TIMEZONE]
      end

      def parse_in_zone(value)
        value ? timezone.parse(value) : nil
      end

      def all_day_date(value)
        Date.parse(value).to_time(:utc)
      end

      def custom_fields
        SiteSetting
          .discourse_post_event_allowed_custom_fields
          .split("|")
          .each_with_object({}) do |setting, fields|
            value = raw_event[setting.to_sym]
            fields[setting] = value if value.present?
          end
      end
    end
  end
end
