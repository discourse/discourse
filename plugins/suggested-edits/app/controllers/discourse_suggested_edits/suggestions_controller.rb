# frozen_string_literal: true

module DiscourseSuggestedEdits
  class SuggestionsController < ::ApplicationController
    RENDERED_PREVIEW_MAX_PER_MINUTE = 30
    MAX_LISTED_SUGGESTIONS = 50

    requires_plugin DiscourseSuggestedEdits::PLUGIN_NAME
    requires_login
    before_action :rate_limit_create!, only: :create
    before_action :rate_limit_revise!, only: :update

    def index
      post = Post.find(params.require(:post_id))
      raise Discourse::NotFound unless guardian.can_see?(post)

      suggestions =
        SuggestedEdit
          .pending
          .where(post_id: post.id)
          .where("suggested_edits.id > ?", params.permit(:after_id)[:after_id].to_i)
      if !guardian.can_review_suggested_edits_for_post?(post)
        suggestions = suggestions.where(user_id: current_user.id)
      end

      page =
        suggestions
          .includes(:user, :applied_by, :edit_changes, :post)
          .order(:id)
          .limit(MAX_LISTED_SUGGESTIONS)
          .to_a

      render_json_dump(
        suggested_edits: serialize_data(page, SuggestedEditSerializer, summary: true),
        remaining_count:
          page.empty? ? 0 : suggestions.where("suggested_edits.id > ?", page.last.id).count,
      )
    end

    def show
      suggestion =
        SuggestedEdit.includes(:user, :applied_by, :edit_changes, :post).find(params[:id])
      raise Discourse::NotFound unless guardian.can_see?(suggestion.post)
      raise Discourse::InvalidAccess unless can_view?(suggestion)

      include_rendered_preview =
        params[:include_rendered_preview].to_s == "true" &&
          guardian.can_review_suggested_edit?(suggestion)

      rate_limit_rendered_preview! if include_rendered_preview

      render_suggested_edit(suggestion, include_rendered_preview: include_rendered_preview)
    end

    def create
      DiscourseSuggestedEdits::CreateSuggestion.call(
        service_params.deep_merge(params: create_params),
      ) do
        on_success { |suggested_edit:| render_suggested_edit(suggested_edit, status: :created) }
        on_model_not_found(:post) { raise Discourse::NotFound }
        on_failed_policy(:can_suggest_edit) { raise Discourse::InvalidAccess }
        on_failed_contract do |contract|
          render_json_error(contract.errors.full_messages.first, status: :bad_request)
        end
        on_failed_step(:validate_payload) do |step|
          render_json_error(step.error, status: :bad_request)
        end
        on_failed_step(:ensure_post_unchanged) do |step|
          render_json_error(step.error, status: :conflict)
        end
        on_failed_step(:ensure_raw_changed) do |step|
          render_json_error(step.error, status: :bad_request)
        end
        on_model_errors(:suggested_edit) do |suggested_edit|
          render_json_error(suggested_edit, status: :bad_request)
        end
        on_failure { render json: failed_json, status: :unprocessable_entity }
      end
    end

    def update
      DiscourseSuggestedEdits::ReviseSuggestion.call(
        service_params.deep_merge(params: update_params),
      ) do
        on_success { |suggested_edit:| render_suggested_edit(suggested_edit) }
        on_model_not_found(:suggested_edit) { raise Discourse::NotFound }
        on_failed_policy(:can_update_suggested_edit) { raise Discourse::InvalidAccess }
        on_failed_policy(:can_suggest_edit) { raise Discourse::InvalidAccess }
        on_failed_contract do |contract|
          render_json_error(contract.errors.full_messages.first, status: :bad_request)
        end
        on_failed_step(:validate_payload) do |step|
          render_json_error(step.error, status: :bad_request)
        end
        on_failed_step(:ensure_pending) { |step| render_json_error(step.error, status: :conflict) }
        on_failed_step(:ensure_post_unchanged) do |step|
          render_json_error(step.error, status: :conflict)
        end
        on_failed_step(:ensure_raw_changed) do |step|
          render_json_error(step.error, status: :bad_request)
        end
        on_failure { render json: failed_json, status: :unprocessable_entity }
      end
    end

    def destroy
      DiscourseSuggestedEdits::WithdrawSuggestion.call(
        service_params.deep_merge(params: { suggestion_id: params[:id] }),
      ) do
        on_success { head :no_content }
        on_model_not_found(:suggested_edit) { raise Discourse::NotFound }
        on_failed_policy(:can_see_post) { raise Discourse::NotFound }
        on_failed_policy(:can_update_suggested_edit) { raise Discourse::InvalidAccess }
        on_failed_policy(:suggestion_is_pending) { render_error("not_pending", :conflict) }
        on_failed_contract do |contract|
          render_json_error(contract.errors.full_messages.first, status: :bad_request)
        end
        on_failure { render json: failed_json, status: :unprocessable_entity }
      end
    end

    def apply
      DiscourseSuggestedEdits::ApplySuggestion.call(
        service_params.deep_merge(params: apply_params),
      ) do
        on_success { head :no_content }
        on_model_not_found(:suggested_edit) { raise Discourse::NotFound }
        on_failed_policy(:can_apply_suggested_edit) { raise Discourse::InvalidAccess }
        on_failed_policy(:can_reword_changes) { raise Discourse::InvalidAccess }
        on_failed_contract do |contract|
          render_json_error(contract.errors.full_messages.first, status: :bad_request)
        end
        on_failed_policy(:suggestion_is_pending) { render_error("not_pending", :conflict) }
        on_model_not_found(:accepted_changes) do
          render_error("invalid_selected_changes", :bad_request)
        end
        on_failed_policy(:post_would_change) { render_error("no_changes", :bad_request) }
        on_failed_step(:apply_changes) do |step|
          render_json_error(step.error, status: :unprocessable_entity)
        end
        on_failed_policy(:suggestion_is_current) { render_error("stale", :conflict) }
        on_failure { render json: failed_json, status: :unprocessable_entity }
      end
    end

    def dismiss
      DiscourseSuggestedEdits::DismissSuggestion.call(
        service_params.deep_merge(params: { suggestion_id: params[:id] }),
      ) do
        on_success { head :no_content }
        on_model_not_found(:suggested_edit) { raise Discourse::NotFound }
        on_failed_policy(:can_see_post) { raise Discourse::NotFound }
        on_failed_policy(:can_review_suggested_edit) { raise Discourse::InvalidAccess }
        on_failed_policy(:suggestion_is_unresolved) { render_error("not_pending", :conflict) }
        on_failed_contract do |contract|
          render_json_error(contract.errors.full_messages.first, status: :bad_request)
        end
        on_failure { render json: failed_json, status: :unprocessable_entity }
      end
    end

    private

    def can_view?(suggestion)
      guardian.can_review_suggested_edit?(suggestion) ||
        guardian.can_update_suggested_edit?(suggestion)
    end

    def create_params
      params.permit(:post_id, :raw, :original_text, :reason).to_h
    end

    def update_params
      params.permit(:raw, :original_text, :reason).to_h.merge(suggestion_id: params[:id])
    end

    def apply_params
      params
        .permit(accepted_change_ids: [], change_overrides: {})
        .to_h
        .merge(suggestion_id: params[:id])
    end

    def rate_limit_create!
      RateLimiter.new(
        current_user,
        "create_suggested_edit",
        SiteSetting.suggested_edits_max_creates_per_minute,
        1.minute,
      ).performed!
    end

    def rate_limit_revise!
      RateLimiter.new(
        current_user,
        "revise_suggested_edit",
        SiteSetting.suggested_edits_max_revisions_per_minute,
        1.minute,
      ).performed!
    end

    # Preview rendering recooks both documents on every request, so cap the
    # optional endpoint. Staff retain the standard RateLimiter exemption.
    def rate_limit_rendered_preview!
      RateLimiter.new(
        current_user,
        "rendered_suggested_edit_preview",
        RENDERED_PREVIEW_MAX_PER_MINUTE,
        1.minute,
      ).performed!
    end

    def render_error(key, status)
      render_json_error(I18n.t("discourse_suggested_edits.errors.#{key}"), status:)
    end

    def render_suggested_edit(suggested_edit, status: :ok, include_rendered_preview: false)
      render json: suggested_edit,
             serializer: SuggestedEditSerializer,
             root: "suggested_edit",
             status: status,
             include_rendered_preview: include_rendered_preview
    end
  end
end
