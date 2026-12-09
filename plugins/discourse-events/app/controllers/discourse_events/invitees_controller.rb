# frozen_string_literal: true

module DiscourseEvents
  class InviteesController < BaseController
    rescue_from Events::OccurrenceResponse::AtCapacity do
      render_json_error(
        I18n.t("discourse_post_event.errors.models.event.max_attendees_reached"),
        422,
      )
    end
    requires_login except: %i[index]

    def index
      DiscourseEvents::Events::ListInvitees.call(
        params: {
          post_id: params[:post_id],
          filter: params[:filter],
          type: params[:type],
          occurrence_key: params[:occurrence_key],
          occurrence_starts_at: params[:occurrence_starts_at],
          recurrence_scope: params[:recurrence_scope] || "this_event",
        },
        guardian:,
      ) do
        on_success do |invitees:, suggested_users:|
          render json: Events::InviteeListSerializer.new(invitees:, suggested_users:)
        end
        on_failed_policy(:can_see_event) { raise Discourse::InvalidAccess }
        on_model_not_found(:event) { raise Discourse::NotFound }
        on_model_not_found(:occurrence) { raise Discourse::NotFound }
        on_failed_contract { raise Discourse::InvalidParameters }
      end
    end

    def update
      DiscourseEvents::Events::UpdateInvitee.call(
        params: {
          status: params.dig(:invitee, :status),
          current_occurrence_key: params.dig(:invitee, :current_occurrence_key),
          recurring: params.dig(:invitee, :recurring) || false,
          event_id: params[:event_id],
          invitee_id: params[:invitee_id],
        },
        guardian:,
      ) do
        on_success { |invitee:| render json: Events::InviteeSerializer.new(invitee) }
        on_failed_policy(:can_act_on_invitee) { raise Discourse::InvalidAccess }
        on_failed_policy(:can_see_event) { raise Discourse::InvalidAccess }
        on_failed_policy(:can_update_attendance) { raise Discourse::InvalidAccess }
        on_failed_policy(:has_capacity) do
          render_json_error(
            I18n.t("discourse_post_event.errors.models.event.max_attendees_reached"),
            422,
          )
        end
        on_model_not_found(:invitee) { raise Discourse::NotFound }
        on_model_not_found(:event) { raise Discourse::NotFound }
        on_failed_contract { raise Discourse::InvalidParameters }
        on_failure { render(json: failed_json, status: :unprocessable_entity) }
      end
    end

    def create
      DiscourseEvents::Events::CreateInvitee.call(
        params: {
          status: params[:invitee][:status],
          current_occurrence_key: params[:invitee][:current_occurrence_key],
          recurring: params[:invitee][:recurring] || false,
          user_id: params[:invitee][:user_id],
          event_id: params[:event_id],
        },
        guardian:,
      ) do
        on_success { |invitee:| render json: Events::InviteeSerializer.new(invitee) }
        on_failed_policy(:can_see_event) { raise Discourse::InvalidAccess }
        on_failed_policy(:can_update_attendance) { raise Discourse::InvalidAccess }
        on_failed_policy(:can_invite_user) { raise Discourse::InvalidAccess }
        on_failed_policy(:has_capacity) do
          render_json_error(
            I18n.t("discourse_post_event.errors.models.event.max_attendees_reached"),
            422,
          )
        end
        on_model_not_found(:event) { raise Discourse::NotFound }
        on_model_not_found(:user) { raise Discourse::NotFound }
        on_model_not_found(:invitee) do |result|
          raise result.exception if result.exception.is_a?(Discourse::InvalidParameters)
          render(json: failed_json, status: :unprocessable_entity)
        end
        on_failed_contract { raise Discourse::InvalidParameters }
        on_failure { render(json: failed_json, status: :unprocessable_entity) }
      end
    end

    def destroy
      DiscourseEvents::Events::DestroyInvitee.call(
        params: {
          post_id: params[:post_id],
          id: params[:id],
        },
        guardian:,
      ) do
        on_success { render json: success_json }
        on_failed_policy(:can_act_on_invitee) { raise Discourse::InvalidAccess }
        on_failed_policy(:can_see_event) { raise Discourse::InvalidAccess }
        on_failed_policy(:can_update_attendance) { raise Discourse::InvalidAccess }
        on_model_not_found(:event) { raise Discourse::NotFound }
        on_model_not_found(:invitee) { raise Discourse::NotFound }
        on_failed_contract { raise Discourse::InvalidParameters }
        on_failure { render(json: failed_json, status: :unprocessable_entity) }
      end
    end
  end
end
