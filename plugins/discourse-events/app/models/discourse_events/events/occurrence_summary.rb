# frozen_string_literal: true

module DiscourseEvents
  module Events
    class OccurrenceSummary
      MAX_SAMPLE_USERS = 5

      def initialize(event, guardian)
        @event = event
        @guardian = guardian
      end

      def as_json(dates)
        return [] if dates.empty?
        current = @event.starts_at
        event_date = dates.first[:event_date]
        recorded = event_date&.attendance_recorded?
        if !recorded && (dates.first[:starts_at] < current || event_date&.finished_at)
          # Standing reservations describe the current series, not its attendance history.
          past = dates.first
          return [
            {
              occurrence_key: @event.occurrence_key(past[:starts_at]),
              starts_at: past[:starts_at].utc.iso8601(3),
              ends_at: past[:ends_at]&.utc&.iso8601(3),
              current: past[:starts_at] == current,
              ended: true,
            },
          ]
        end
        starts = dates.pluck(:starts_at)
        attendance =
          if recorded
            AttendanceHistory.attendance(event_date)
          else
            OccurrenceResponse.attendance(@event, *starts)
          end
        can_display = @guardian.can_display_invitee_details?(@event)
        own =
          if @guardian.user && can_display
            attendance
              .where("effective.user_id = ?", @guardian.user.id)
              .pluck("effective.starts_at", "effective.status")
              .to_h
          else
            {}
          end

        if can_display
          counts = attendance.group("effective.starts_at", "effective.status").count
          samples = sample_users(attendance)
        end

        dates.map do |date|
          starts_at = date.fetch(:starts_at).utc
          item = {
            occurrence_key: @event.occurrence_key(starts_at),
            starts_at: starts_at.iso8601(3),
            ends_at: date[:ends_at]&.utc&.iso8601(3),
            current: starts_at == current,
            ended: !!recorded || EventDate.ended?(starts_at, date[:ends_at]),
            status: Invitee.statuses.key(own[starts_at]),
          }
          if can_display
            going = counts.fetch([starts_at, Invitee.statuses[:going]], 0)
            item.merge!(
              going:,
              interested: counts.fetch([starts_at, Invitee.statuses[:interested]], 0),
              at_capacity: @event.max_attendees.present? && going >= @event.max_attendees,
              sample_users: samples.fetch(starts_at, []),
            )
          end
          item
        end
      end

      private

      def sample_users(attendance)
        ranked =
          attendance.where("effective.status = ?", Invitee.statuses[:going]).select(
            "effective.*, ROW_NUMBER() OVER (PARTITION BY effective.starts_at ORDER BY effective.user_id) AS position",
          )
        pairs =
          Invitee
            .unscoped
            .from(ranked, :ranked)
            .where(
              "ranked.position <= ?",
              [SiteSetting.displayed_invitees_limit, MAX_SAMPLE_USERS].min,
            )
            .order("ranked.position")
            .pluck("ranked.starts_at", "ranked.user_id")
        users =
          User
            .where(id: pairs.map(&:last).uniq)
            .index_by(&:id)
            .transform_values do |user|
              BasicUserSerializer.new(user, scope: @guardian, root: false).as_json
            end
        pairs.group_by(&:first).transform_values { |rows| rows.filter_map { |_, id| users[id] } }
      end
    end
  end
end
