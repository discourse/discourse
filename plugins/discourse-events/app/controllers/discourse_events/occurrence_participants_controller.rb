# frozen_string_literal: true

module DiscourseEvents
  class OccurrenceParticipantsController < BaseController
    PAGE_SIZE = 50

    def index
      event = Events::Event.find(params[:event_id])
      guardian.ensure_can_see!(event.post)
      raise Discourse::InvalidAccess unless guardian.can_display_invitee_details?(event)

      status = params[:status].presence
      if Events::Invitee.statuses.keys.map(&:to_s).exclude?(status)
        raise Discourse::InvalidParameters.new(:status)
      end

      date =
        if params[:occurrence_key].present?
          event.occurrence_for_key(params[:occurrence_key], include_past: true)
        else
          starts_at = Events::Finder.time_param(params.require(:starts_at), :starts_at)
          event.occurrence_for_legacy_start(starts_at, include_past: true)
        end
      raise Discourse::InvalidParameters.new(:starts_at) unless date
      users =
        if date[:event_date]&.attendance_recorded?
          User.where(
            id:
              Events::AttendanceHistory.where(
                event_date_id: date[:event_date].id,
                status: Events::Invitee.statuses.fetch(status.to_sym),
              ).select(:user_id),
          )
        elsif date[:starts_at] >= event.starts_at && !date[:event_date]&.finished_at
          Events::OccurrenceResponse.users(event, date[:starts_at], status)
        else
          User.none
        end
      if params[:filter].present?
        filter = ActiveRecord::Base.sanitize_sql_like(params[:filter].downcase)
        users = users.where("users.username_lower LIKE ?", "%#{filter}%")
      end
      if params[:after_user_id].present?
        after_user_id = Integer(params[:after_user_id], exception: false)
        raise Discourse::InvalidParameters.new(:after_user_id) unless after_user_id
        users = users.where("users.id > ?", after_user_id)
      end
      page = users.reorder("users.id").limit(PAGE_SIZE + 1).to_a
      has_more = page.size > PAGE_SIZE
      page.pop if has_more
      render json: {
               users: serialize_data(page, BasicUserSerializer),
               next_user_id: (page.last.id if has_more),
             }
    end
  end
end
