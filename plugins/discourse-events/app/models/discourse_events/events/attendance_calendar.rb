# frozen_string_literal: true

module DiscourseEvents
  module Events
    class AttendanceCalendar
      def self.page(relation, user, statuses, after:, before:, occurrence_limit:)
        result = {}
        event_limit = relation.limit_value
        batch_size = [event_limit, 25].max
        offset = 0
        loop do
          events = relation.limit(batch_size).offset(offset).to_a
          break if events.empty?
          calendar = new(user, events.map(&:id), statuses, after:, before:)

          events.each do |event|
            dates =
              if event.recurring?
                calendar.occurrences_for(event, after:, before:, limit: occurrence_limit)
              else
                [{ starts_at: event.original_starts_at, ends_at: event.original_ends_at }]
              end
            result[event] = dates if dates.present?
            return result if result.size == event_limit
          end
          break if events.size < batch_size
          offset += batch_size
        end
        result
      end

      def initialize(user, event_ids, statuses, after:, before:)
        @statuses = statuses
        @invitees = Invitee.where(user:, post_id: event_ids).index_by(&:post_id)
        responses =
          OccurrenceResponse.where(invitee_id: @invitees.values.map(&:id), starts_at: after..)
        responses = responses.where(starts_at: ...before) if before
        @responses = responses.group_by(&:invitee_id)
        @history =
          AttendanceHistory
            .dates_for(user, statuses, after:, before:)
            .where(event_id: event_ids)
            .group_by(&:event_id)
      end

      def occurrences_for(event, after:, before:, limit:)
        archived_dates =
          Array(@history[event.id]).map do |date|
            { starts_at: date.starts_at, ends_at: date.ends_at }
          end
        invitee = @invitees[event.id]
        if invitee
          live_start = [after, event.starts_at].max
          recorded_starts =
            event
              .event_dates
              .filter_map do |date|
                date.starts_at if date.attendance_recorded? && date.starts_at >= live_start
              end
              .to_set
          upcoming =
            projected_dates(
              event,
              invitee,
              after: live_start,
              before:,
              limit: limit + recorded_starts.size,
            )
          archived_dates.concat(
            upcoming.reject { |date| recorded_starts.include?(date[:starts_at]) },
          )
        end
        archived_dates.sort_by { |date| date[:starts_at] }.first(limit)
      end

      private

      def projected_dates(event, invitee, after:, before:, limit:)
        responses = Array(@responses[invitee.id]).to_h { |row| [row.starts_at, row.status] }
        if invitee.recurring?
          return(
            event
              .recurring_occurrences(after:, before:, limit: limit + responses.size)
              .select do |date|
                @statuses.include?(responses.fetch(date[:starts_at], Invitee.statuses[:going]))
              end
              .first(limit)
          )
        end

        responses = { event.starts_at => invitee.status }.merge(responses)

        responses
          .sort
          .lazy
          .filter_map do |start, status|
            next if !@statuses.include?(status) || start < after || (before && start >= before)
            next({ starts_at: start, ends_at: event.ends_at }) if start == event.starts_at

            date =
              event.recurring_occurrences(after: start, before: start + 1.second, limit: 1).first
            date if date && date[:starts_at] == start
          end
          .first(limit)
      end
    end
  end
end
