# frozen_string_literal: true

module DiscourseEvents
  module Events
    class OccurrenceResponse < ActiveRecord::Base
      self.table_name = "discourse_event_occurrence_responses"
      belongs_to :invitee

      class AtCapacity < Discourse::InvalidParameters
      end

      def self.users(event, starts_at, status)
        ids =
          attendance(event, starts_at).where(
            "effective.status = ?",
            Invitee.statuses.fetch(status.to_sym),
          ).select("effective.user_id")
        User.where(id: ids)
      end

      def self.attendance(event, *starts)
        dates =
          starts.map { |date| sanitize_sql_array(["(CAST(? AS timestamp))", date.utc]) }.join(", ")
        source =
          event
            .invitees
            .except(:includes)
            .joins("CROSS JOIN (VALUES #{dates}) AS dates(starts_at)")
            .joins(<<~SQL)
            LEFT JOIN discourse_event_occurrence_responses responses
              ON responses.invitee_id = discourse_post_event_invitees.id
             AND responses.starts_at = dates.starts_at
          SQL
            .select(sanitize_sql_array([<<~SQL, event.starts_at]))
            dates.starts_at, discourse_post_event_invitees.user_id,
            COALESCE(responses.status, CASE
              WHEN dates.starts_at = ? THEN discourse_post_event_invitees.status
              WHEN discourse_post_event_invitees.recurring THEN #{Invitee.statuses[:going]}
            END) AS status
          SQL

        Invitee.unscoped.from(source, :effective)
      end

      def self.ensure_series_capacity!(event, user_id)
        return unless event.max_attendees && event.recurring?
        others = event.invitees.except(:includes).where.not(user_id:)
        regulars = others.where(recurring: true).count
        raise AtCapacity.new(:max_attendees) if regulars >= event.max_attendees

        # Only dates with explicit responses can differ from the standing reservations.
        full_dates =
          joins(
            "JOIN discourse_post_event_invitees ON discourse_post_event_invitees.id = discourse_event_occurrence_responses.invitee_id",
          )
            .where(invitee_id: others.select(:id))
            .where("starts_at > ?", event.starts_at)
            .group(:starts_at)
            .having(<<~SQL, regulars, Invitee.statuses[:going], event.max_attendees)
            ? + SUM((discourse_event_occurrence_responses.status = ?)::int
                - discourse_post_event_invitees.recurring::int) >= ?
          SQL
        exceptions =
          where(invitee_id: event.invitees.except(:includes).where(user_id:).select(:id))
            .where.not(status: Invitee.statuses[:going])
            .select(:starts_at)
        reserved_starts = full_dates.where.not(starts_at: exceptions).pluck(:starts_at).to_set
        return if reserved_starts.empty?

        # Responses can outlive a change to the series rule. Only dates still on
        # the schedule can prevent a new standing reservation.
        first, last = reserved_starts.minmax
        dates =
          event.recurring_occurrences(
            after: first,
            before: last + 1.second,
            limit: (last.to_date - first.to_date).to_i + 2,
          )
        if dates.any? { |date| reserved_starts.include?(date[:starts_at]) }
          raise AtCapacity.new(:max_attendees)
        end
      end

      def self.respond!(event:, guardian:, starts_at:, status:, occurrence_key: nil)
        guardian.ensure_can_see!(event.post)
        if status && !Invitee.statuses.keys.map(&:to_s).include?(status)
          raise Discourse::InvalidParameters.new(:status)
        end

        changed_invitee =
          event.with_lock do
            raise Discourse::InvalidAccess unless event.can_user_update_attendance?(guardian.user)
            date =
              (
                if occurrence_key
                  event.occurrence_for_key(occurrence_key)
                else
                  event.occurrence_for_legacy_start(starts_at)
                end
              )
            raise Discourse::InvalidParameters.new(:starts_at) unless date
            starts_at = date[:starts_at]
            raise Discourse::InvalidAccess if EventDate.ended?(starts_at, date[:ends_at])

            invitee = event.invitees.find_or_initialize_by(user: guardian.user)
            return if !invitee.persisted? && status.nil?
            invitee.save! if invitee.new_record?
            current = starts_at == event.starts_at
            response = find_or_initialize_by(invitee:, starts_at:)
            requested = Invitee.statuses[status.to_sym] if status
            return if response.persisted? && requested == response.status
            effective =
              response.status ||
                (current ? invitee.status : (Invitee.statuses[:going] if invitee.recurring?))
            new_status = requested || (Invitee.statuses[:going] if invitee.recurring?)
            return if status.nil? && response.new_record? && effective == new_status
            if new_status == Invitee.statuses[:going] && effective != new_status &&
                 event.max_attendees &&
                 attendance(event, starts_at).where("effective.status = ?", new_status).count >=
                   event.max_attendees
              raise AtCapacity.new(:max_attendees)
            end

            if status
              response.update!(status: new_status)
            elsif response.persisted?
              response.destroy!
            end

            if current
              invitee.update_columns(status: new_status, updated_at: Time.current)
              invitee
            end
          end
        if changed_invitee
          changed_invitee.sync_chat_channel_members
          changed_invitee.update_topic_tracking!
          changed_invitee.publish_status_changed!(acting_user: guardian.user)
        end
        event.publish_update!
      end
    end
  end
end

# == Schema Information
#
# Table name: discourse_event_occurrence_responses
#
#  id         :bigint           not null, primary key
#  starts_at  :datetime         not null
#  status     :integer          not null
#  invitee_id :bigint           not null
#
# Indexes
#
#  idx_on_invitee_id_starts_at_1dafbe63d5  (invitee_id,starts_at) UNIQUE
#
# Foreign Keys
#
#  fk_rails_...  (invitee_id => discourse_post_event_invitees.id) ON DELETE => cascade
#
