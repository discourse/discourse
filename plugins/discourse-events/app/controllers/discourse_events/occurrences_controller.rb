# frozen_string_literal: true

module DiscourseEvents
  class OccurrencesController < BaseController
    requires_login only: [:update]

    def index
      render_occurrences(params[:starts_at])
    end

    def update
      starts_at = Events::Finder.time_param(params.require(:starts_at), :starts_at)
      raise Discourse::InvalidParameters.new(:status) unless params.key?(:status)
      Events::OccurrenceResponse.respond!(
        event:,
        guardian:,
        starts_at:,
        status: params[:status].presence,
      )
      render_occurrences(params[:window_starts_at])
    rescue Events::OccurrenceResponse::AtCapacity
      render_json_error(
        I18n.t("discourse_post_event.errors.models.event.max_attendees_reached"),
        422,
      )
    end

    private

    def event
      @event ||= Events::Event.includes(:event_dates).find(params[:event_id])
    end

    def render_occurrences(start_param)
      guardian.ensure_can_see!(event.post)
      start = Events::Finder.time_param(start_param, :starts_at)
      return render json: { occurrences: [] } unless event.recurring? || start
      date = event.occurrence_at(start, include_past: true)
      raise Discourse::NotFound if start && !date
      date ||= {
        starts_at: event.starts_at,
        ends_at: event.ends_at,
        event_date: event.current_event_date,
      }
      dates = [date]
      if date[:starts_at] >= event.starts_at && !date[:event_date]&.finished_at &&
           !date[:event_date]&.attendance_recorded?
        dates.concat(event.recurring_occurrences(after: date[:starts_at] + 1.second, limit: 5))
      end
      render json: { occurrences: Events::OccurrenceSummary.new(event, guardian).as_json(dates) }
    end
  end
end
