# frozen_string_literal: true

module DiscourseEvents
  module Events
    class OccurrenceSchedule
      ATTRIBUTES = %w[original_starts_at recurrence recurrence_until timezone all_day].freeze
      KEY_FORMAT =
        /\A(?:(?<namespace>r[1-9]\d{0,18})\.)?(?<revision>0|[1-9]\d{0,9}):(?<day>\d{4}-\d{2}-\d{2})\z/

      def initialize(event)
        @event = event
        @schedules = {}
      end

      def identity(start, revision = revision_at(start))
        day = nominal_day(schedule(revision), start)
        original = start

        # A date keeps its identity only while it occurs in every intervening
        # schedule. Removing and later reintroducing it creates a new meeting.
        while revision.positive?
          previous = start_on(schedule(revision - 1), day)
          break unless previous
          revision -= 1
          original = previous
        end

        key = "#{revision}:#{day.iso8601}"
        namespace = @event.occurrence_namespace
        [namespace ? "#{namespace}.#{key}" : key, original]
      end

      def ambiguous_start?(start)
        revision = revision_at(start)
        return false if revision.zero?
        key = identity(start, revision).first
        revision.times.any? do |index|
          previous = schedule(index)
          previous_start = start_on(previous, nominal_day(previous, start))
          previous_start == start && identity(start, index).first != key
        end
      end

      def resolve(key, include_past:)
        match = KEY_FORMAT.match(key.to_s)
        return unless match && match[:namespace] == @event.occurrence_namespace
        return if match[:revision].to_i > @event.schedule_history.size
        day = Date.iso8601(match[:day])
        return if day > nominal_day(@event, @event.starts_at) + 10.years

        if start = start_on(@event, day)
          occurrence = @event.occurrence_at(start, include_past:)
          return occurrence if occurrence && identity(occurrence[:starts_at]).first == key
        end

        return unless include_past && day <= Time.current.utc.to_date + 1
        candidates = (day - 1).in_time_zone("UTC")...(day + 2).in_time_zone("UTC")
        dates =
          if @event.association(:event_dates).loaded?
            @event.event_dates.select { |date| candidates.cover?(date.starts_at) }
          else
            @event.event_dates.where(starts_at: candidates)
          end
        dates.each do |date|
          next if date.starts_at > Time.current
          next if date.withdrawn?
          if identity(date.starts_at).first == key
            return { starts_at: date.starts_at, ends_at: date.ends_at, event_date: date }
          end
        end
        nil
      rescue Date::Error
        nil
      end

      def reconcile_responses!(previous, previous_date)
        invitees = Invitee.unscoped.where(post_id: @event.id)
        responses = OccurrenceResponse.where(invitee_id: invitees.select(:id))
        cutoff = Time.current
        cutoff = [cutoff, previous_date.starts_at].min if previous_date && !previous_date.ended?

        moves = {}
        responses
          .where(starts_at: cutoff..)
          .distinct
          .pluck(:starts_at)
          .each do |start|
            replacement = start_on(@event, nominal_day(previous, start))
            if replacement.nil? || replacement < cutoff
              responses.where(starts_at: start).delete_all
            elsif replacement != start
              moves[start] = replacement
            end
          end

        # Clear the destination first when a timezone edit shifts consecutive
        # daily meetings into another meeting's former UTC instant.
        earlier, later = moves.sort.partition { |start, replacement| replacement < start }
        (earlier + later.reverse).each do |start, replacement|
          responses.where(starts_at: start).update_all(starts_at: replacement)
        end
      end

      def nominal_day(event, time)
        time.in_time_zone(event.rrule_timezone).to_date
      end

      private

      def revision_at(start)
        history = @event.schedule_history
        return 0 if history.empty?
        instant = start.utc.iso8601(6)
        history.bsearch_index { |entry| entry.fetch("changed_at") > instant } || history.size
      end

      def schedule(index)
        return @event if index == @event.schedule_history.length
        snapshot = @event.schedule_history.fetch(index)
        @schedules[snapshot] ||= Event.new(snapshot.slice(*ATTRIBUTES))
      end

      def start_on(event, day)
        return if !event.recurring? || day < nominal_day(event, event.original_starts_at)
        zone = event.rrule_timezone
        midnight = day.in_time_zone(zone)
        event
          .recurring_occurrences(after: midnight, before: (day + 1).in_time_zone(zone), limit: 1)
          .first
          &.fetch(:starts_at)
      end
    end
  end
end
