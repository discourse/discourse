# frozen_string_literal: true

module DiscourseEvents
  module Events
    class ListInvitees
      include Service::Base

      MAX_INVITEES = 200
      RECURRENCE_SCOPES = %w[this_event first_event_only this_and_following].freeze

      params do
        attribute :post_id, :integer
        attribute :filter, :string
        attribute :occurrence_key, :string
        attribute :occurrence_starts_at, :datetime
        attribute :recurrence_scope, :string, default: "this_event"
        attribute :type, :symbol

        validates :post_id, presence: true
        validates :recurrence_scope, inclusion: { in: RECURRENCE_SCOPES }
        validates :type, inclusion: { in: Invitee.statuses.keys }, allow_blank: true
      end

      model :event
      policy :can_see_event
      only_if(:specific_occurrence?) { model :occurrence }
      model :invitees, optional: true
      model :suggested_users, optional: true

      private

      def fetch_event(params:)
        Event.find_by(id: params.post_id)
      end

      def can_see_event(guardian:, event:)
        guardian.can_see?(event.post) && guardian.can_display_invitee_details?(event)
      end

      def specific_occurrence?(event:, params:)
        params.recurrence_scope == "this_event" &&
          (params.occurrence_key.present? || (event.recurring? && params.occurrence_starts_at))
      end

      def fetch_occurrence(event:, params:)
        if params.occurrence_key.present?
          event.occurrence_for_key(params.occurrence_key)
        else
          event.occurrence_for_legacy_start(params.occurrence_starts_at)
        end
      end

      def fetch_invitees(event:, params:)
        invitees = event.invitees
        if occurrence = context[:occurrence]
          effective = OccurrenceResponse.attendance(event, occurrence.fetch(:starts_at))
          invitees =
            invitees
              .except(:includes)
              .preload(:user)
              .with(attendance: effective.select("effective.*"))
              .joins(
                "INNER JOIN attendance ON attendance.user_id = discourse_post_event_invitees.user_id",
              )
              .select("discourse_post_event_invitees.*, attendance.status AS status")
          invitees = invitees.order("attendance.status, users.username_lower")
          invitees =
            invitees.where(
              "attendance.status = ?",
              Invitee.statuses[params.type],
            ) if params.type.present?
        elsif event.recurring? && params.type == :going &&
              params.recurrence_scope == "this_and_following"
          invitees = invitees.where(recurring: true)
        else
          invitees = invitees.with_status(params.type) if params.type.present?
          if event.recurring? && params.type == :going &&
               params.recurrence_scope == "first_event_only"
            invitees = invitees.where(recurring: false)
          end
        end

        invitees = invitees.matching_username(params.filter) if params.filter.present?
        invitees = invitees.order(%i[status username_lower]) if invitees.order_values.empty?
        invitees.limit(MAX_INVITEES)
      end

      def fetch_suggested_users(guardian:, event:, params:)
        return User.none if params.filter.blank?
        return User.none unless guardian.can_act_on_discourse_post_event?(event)
        event.suggested_users(params.filter, type: params.type)
      end
    end
  end
end
