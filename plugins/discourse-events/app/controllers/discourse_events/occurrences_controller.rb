# frozen_string_literal: true

module DiscourseEvents
  class OccurrencesController < BaseController
    requires_login only: [:update]

    def index
      render_occurrences(params[:starts_at], params[:occurrence_key].presence)
    end

    def update
      starts_at = Events::Finder.time_param(params[:starts_at], :starts_at)
      params.require(:starts_at) if params[:occurrence_key].blank? && starts_at.nil?
      raise Discourse::InvalidParameters.new(:status) unless params.key?(:status)
      Events::OccurrenceResponse.respond!(
        event:,
        guardian:,
        starts_at:,
        status: params[:status].presence,
        occurrence_key: params[:occurrence_key].presence,
      )
      render_occurrences(params[:window_starts_at], params[:window_occurrence_key].presence)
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

    def render_occurrences(start_param, key)
      guardian.ensure_can_see!(event.post)
      start = Events::Finder.time_param(start_param, :starts_at)
      return render json: { occurrences: [] } unless event.recurring? || start || key
      date =
        (
          if key
            event.occurrence_for_key(key, include_past: true)
          else
            event.occurrence_for_legacy_start(start, include_past: true)
          end
        )
      raise Discourse::NotFound if (key || start) && !date
      return render json: { occurrences: [] } if !date && event.current_event_date&.withdrawn?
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
