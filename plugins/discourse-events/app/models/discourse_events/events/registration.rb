# frozen_string_literal: true

module DiscourseEvents
  module Events
    class Registration < ActiveRecord::Base
      self.table_name = "discourse_event_registrations"
      REPORT_USER_FIELD = "event_registration_report_user_id"
      REPORT_EVENT_FIELD = "event_registration_report_event_id"
      SUMMARY_FIELD = "event_registration_summary"
      TEXT_TRIGGERS = %w[@ # :].freeze
      WORD_JOINER = "\u2060"

      class InvalidSubmission < StandardError
      end

      belongs_to :event
      scope :unreported, -> { where(report_post_id: nil, report_skipped: false) }
      scope :active, -> { where(withdrawn_at: nil) }
      scope :pending_withdrawal,
            -> do
              where.not(withdrawn_at: nil).where(withdrawal_post_id: nil, report_skipped: false)
            end
      after_create_commit :enqueue_report

      def self.report_topic?(topic_id)
        topic_id.present? && TopicCustomField.exists?(topic_id:, name: REPORT_EVENT_FIELD)
      end

      def self.record_attendance!(event:, user:, acting_user:, params:)
        return yield unless params.status == :going

        event.with_lock do
          return yield unless event.registration_form || params.registration
          raise Discourse::InvalidAccess unless user == acting_user

          data = JSON.parse(params.registration.to_s)
          unless data.is_a?(Hash) && data["key"].is_a?(String) &&
                   /\A[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}\z/i.match?(data["key"]) &&
                   data["answers"].is_a?(Hash)
            raise InvalidSubmission, I18n.t("event_registration.required")
          end

          if exists?(event:, user_id: user.id, submission_key: data["key"])
            return Invitee.find_by!(post_id: event.id, user_id: user.id)
          end
          unless event.registration_form && data["revision"] == event.registration_revision
            raise InvalidSubmission, I18n.t("event_registration.changed")
          end

          form = FormDefinition.new(event.registration_form)
          answers = data["answers"].slice(*form.answer_fields.pluck("id"))
          invalid = form.invalid_answers(answers).first
          if invalid
            raise InvalidSubmission, I18n.t("event_registration.invalid", label: invalid["label"])
          end

          raise Discourse::InvalidAccess unless event.can_user_update_attendance?(user)
          # Serialize the identity snapshot with account deletion and anonymization.
          user = User.lock("FOR SHARE").find(user.id)
          create!(
            event:,
            user_id: user.id,
            submission_key: data["key"],
            username: user.username,
            email: user.email,
            occurrence_starts_at: occurrence(event, data, recurring: params.recurring),
            recurring: params.recurring,
            report_skipped: !event.registration_notify,
            definition: event.registration_form,
            answers:,
          )
          yield
        end
      rescue JSON::ParserError
        raise InvalidSubmission, I18n.t("event_registration.required")
      end

      def self.carry_forward!(from:, to:, completed_starts_at:)
        return unless from.registration_form && to.registration_form
        return if from.registration_form_id != to.registration_form_id

        # A new post resolves the library form again, but a published series
        # keeps the questions its attendees answered.
        if to.registration_form != from.registration_form
          to.update_column(:registration_form, from.registration_form)
        end

        # Only the most recent RSVP follows the member. Filter after selecting it
        # so a withdrawal or a one-off RSVP cannot revive an older registration.
        attendees = Invitee.unscoped.with_status(:going).where(post_id: to.id, recurring: true)
        latest =
          from
            .registrations
            .where(user_id: attendees.select(:user_id))
            .select("DISTINCT ON (user_id) id")
            .order(:user_id, id: :desc)
        continuing =
          from.registrations.active.where(
            id: latest,
            recurring: true,
            definition: from.registration_form,
          )

        # Preserve past answers and their report links on the archived topic.
        continuing
          .where(occurrence_starts_at: ..completed_starts_at)
          .find_in_batches do |batch|
            to.registrations.insert_all!(
              batch.map do |registration|
                registration.attributes_for_occurrence(to.original_starts_at)
              end,
            )
          end

        # Until the selected occurrence arrives there is just one submission,
        # even when the calendar selection is several topics ahead.
        moved =
          continuing.where("occurrence_starts_at > ?", completed_starts_at).update_all(
            event_id: to.id,
          )
        return if moved.zero?

        if from.registration_topic_id
          from.update_column(:registration_summary_pending, true)
          DB.after_commit { enqueue_report_for(from.id) }
        end
        DB.after_commit { enqueue_report_for(to.id) } if to.registrations.unreported.exists?
      end

      def attributes_for_occurrence(starts_at)
        slice(
          :user_id,
          :username,
          :email,
          :submission_key,
          :created_at,
          :definition,
          :answers,
        ).merge(occurrence_starts_at: starts_at, recurring: true, report_skipped: true)
      end

      def self.withdraw!(event:, user_id:)
        return if user_id.blank?
        submissions = active.where(event:, user_id:)
        if event.recurring?
          # Each member has one invitee row for the whole series.
          latest =
            where(event:, user_id:).select(
              "DISTINCT ON (user_id) user_id, occurrence_starts_at",
            ).order(:user_id, id: :desc)
          submissions =
            submissions.where("(user_id, occurrence_starts_at) IN (?)", latest).where(
              "recurring OR occurrence_starts_at >= ?",
              event.starts_at,
            )
        end
        withdrawn = submissions.update_all(withdrawn_at: Time.current)
        DB.after_commit { enqueue_report_for(event.id) } if withdrawn > 0
      end

      def self.enqueue_report_for(event_id)
        Jobs.enqueue(:report_event_registrations, event_id:)
      rescue StandardError => e
        # The change has committed. The scheduled job will retry the pending report.
        Discourse.warn_exception(
          e,
          message: "Could not enqueue the registration report for event #{event_id}",
        )
      end

      def self.summary_body(event)
        registered = event.registrations.active.distinct.count(:user_id)
        withdrawn =
          event
            .registrations
            .where.not(withdrawn_at: nil)
            .where.not(user_id: event.registrations.active.select(:user_id))
            .distinct
            .count(:user_id)
        [
          I18n.t(
            "event_registration.report.summary",
            event: "[#{escape_markdown(event.post.topic.title)}](#{event.post.url})",
          ),
          [
            (
              if (title = event.registration_form&.dig("title")).present?
                "**#{I18n.t("event_registration.report.form")}:** #{escape_markdown(title)}"
              end
            ),
            "**#{I18n.t("event_registration.report.registered")}:** #{registered}",
            ("**#{I18n.t("event_registration.report.withdrawn")}:** #{withdrawn}" if withdrawn > 0),
          ].compact.join("\n"),
        ].join("\n\n")
      end

      # Mentions, hashtags and emoji still expand after Markdown escaping. A word joiner prevents that.
      def self.escape_markdown(text)
        text
          .to_s
          .squish
          .gsub(/[!-\/:-@\[-`{-~]/) do |character|
            "\\#{character}#{WORD_JOINER if TEXT_TRIGGERS.include?(character)}"
          end
      end

      def self.occurrence(event, data, recurring:)
        return event.starts_at if data["occurrence"].blank?
        requested = Time.iso8601(data["occurrence"])
        return event.starts_at if requested.to_i == event.starts_at.to_i
        if requested > event.starts_at && event.recurrence.present?
          next_date = event.calculate_next_occurrence_from(requested)&.fetch(:starts_at)
          if next_date && next_date.to_i == requested.to_i
            # A non-recurring invitee only attends the current occurrence.
            raise InvalidSubmission, I18n.t("event_registration.future_single") unless recurring
            return next_date
          end
        end
        raise InvalidSubmission, I18n.t("event_registration.changed")
      rescue ArgumentError, TypeError
        raise InvalidSubmission, I18n.t("event_registration.changed")
      end

      def display_answer(field)
        value = answers[field["id"]]
        return value unless field["choices"]
        if value.is_a?(Array)
          return(
            field["choices"]
              .filter_map { |option| option["label"] if value.include?(option["id"]) }
              .join(", ")
          )
        end
        field["choices"].find { |option| option["id"] == value }&.fetch("label")
      end

      def answer_fields
        FormDefinition.new(definition).answer_fields
      end

      def report_body
        topic = event.post.topic
        intro =
          I18n.t(
            "event_registration.report.intro",
            username: "@#{username}",
            event: "[#{escape_markdown(topic.title)}](#{event.post.url})",
          )
        details = {
          occurrence: report_time(occurrence_starts_at, event.timezone, date_only: event.all_day),
        }
        if event.recurrence.present?
          details[:rsvp_scope] = I18n.t(
            recurring ? "event_registration.recurring" : "event_registration.single",
          )
        end
        if definition["title"].present? &&
             definition["title"] != event.registration_form&.dig("title")
          details[:form] = escape_markdown(definition["title"])
        end
        details[:submitted_at] = report_time(created_at, "UTC")
        details =
          details.map { |key, value| "**#{I18n.t("event_registration.report.#{key}")}:** #{value}" }
        [intro, details.join("\n"), answers_table].compact.join("\n\n")
      end

      def withdrawn_note
        "**#{I18n.t("event_registration.report.withdrawn_at")}:** #{report_time(withdrawn_at, "UTC")}"
      end

      private

      def answers_table
        fields = answer_fields
        return if fields.empty?
        header = [
          "| #{I18n.t("event_registration.report.question")} | #{I18n.t("event_registration.report.answer")} |",
          "| --- | --- |",
        ]
        rows =
          fields.map do |field|
            "| #{escape_markdown(field["label"])} | #{report_answer(display_answer(field))} |"
          end
        (header + rows).join("\n")
      end

      def report_answer(value)
        if value.in?([true, false])
          return I18n.t("event_registration.report.#{value ? "yes" : "no"}")
        end
        lines = value.to_s.lines.map { |line| escape_markdown(line.strip) }.reject(&:empty?)
        lines.empty? ? "—" : lines.join("<br>")
      end

      def report_time(time, timezone, date_only: false)
        if date_only
          date = time.utc.to_date
          return "[date=#{date.iso8601}]" if SiteSetting.discourse_local_dates_enabled
          return I18n.l(date, format: :date_only)
        end

        local = time.in_time_zone(ActiveSupport::TimeZone[timezone.presence || "UTC"] || "UTC")
        unless SiteSetting.discourse_local_dates_enabled
          return "#{I18n.l(local, format: :long).squish} #{local.strftime("%Z")}"
        end
        "[date=#{local.strftime("%Y-%m-%d")} time=#{local.strftime("%H:%M:%S")} timezone=\"#{local.time_zone.tzinfo.name}\"]"
      end

      def escape_markdown(text)
        self.class.escape_markdown(text)
      end

      def enqueue_report
        self.class.enqueue_report_for(event_id)
      end
    end
  end
end

# == Schema Information
#
# Table name: discourse_event_registrations
#
#  id                   :bigint           not null, primary key
#  answers              :jsonb            not null
#  definition           :jsonb            not null
#  email                :string           not null
#  occurrence_starts_at :datetime         not null
#  recurring            :boolean          not null
#  report_skipped       :boolean          default(FALSE), not null
#  submission_key       :uuid             not null
#  username             :string           not null
#  withdrawn_at         :datetime
#  created_at           :datetime         not null
#  updated_at           :datetime         not null
#  event_id             :bigint           not null
#  report_post_id       :bigint
#  user_id              :integer          not null
#  withdrawal_post_id   :bigint
#
# Indexes
#
#  idx_on_event_id_user_id_submission_key_d4b3cd1ae8  (event_id,user_id,submission_key) UNIQUE
#  idx_unreported_event_registration_withdrawals      (event_id) WHERE ((withdrawn_at IS NOT NULL) AND (withdrawal_post_id IS NULL))
#  idx_unreported_event_registrations                 (event_id) WHERE (report_post_id IS NULL)
#  index_discourse_event_registrations_on_user_id     (user_id)
#
