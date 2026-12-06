# frozen_string_literal: true

module DiscourseEvents
  module Events
    class AttendanceHistory < ActiveRecord::Base
      self.table_name = "discourse_event_attendance_history"

      # The event lock keeps the capture and rollover ordered with RSVP changes.
      def self.record!(event, date)
        return unless date.ended? && !date.attendance_recorded?
        if EventDate
             .where(id: date.id, attendance_recorded: false)
             .update_all(attendance_recorded: true)
             .zero?
          return
        end

        source = OccurrenceResponse.attendance(event, date.starts_at)
        DB.exec(<<~SQL, date_id: date.id)
          INSERT INTO discourse_event_attendance_history (event_date_id, user_id, status)
          SELECT :date_id, effective.user_id, effective.status
          FROM (#{source.select("effective.user_id, effective.status").to_sql}) effective
          WHERE effective.status IS NOT NULL
        SQL
      end

      def self.dates_for(user, statuses, after:, before:)
        dates =
          EventDate.where(id: where(user_id: user.id, status: statuses).select(:event_date_id))
        dates = dates.where(starts_at: after..) if after
        dates = dates.where(starts_at: ...before) if before
        dates
      end

      def self.attendance(date)
        rows =
          where(event_date_id: date.id).select(
            sanitize_sql_array(["?::timestamp AS starts_at, user_id, status", date.starts_at]),
          )
        unscoped.from(rows, :effective)
      end
    end
  end
end

# == Schema Information
#
# Table name: discourse_event_attendance_history
#
#  status        :integer          not null
#  event_date_id :bigint           not null, primary key
#  user_id       :integer          not null, primary key
#
# Indexes
#
#  index_discourse_event_attendance_history_on_user_id  (user_id)
#
# Foreign Keys
#
#  fk_rails_...  (event_date_id => discourse_calendar_post_event_dates.id) ON DELETE => cascade
#  fk_rails_...  (user_id => users.id) ON DELETE => cascade
#
