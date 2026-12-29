# frozen_string_literal: true

class DiscourseSolved::AnswerController < ::ApplicationController
  requires_plugin DiscourseSolved::PLUGIN_NAME

  before_action :limit_accepts, only: %i[accept unaccept]

  def show
    topic = Topic.with_deleted.find(params.require(:topic_id))
    guardian.ensure_can_see!(topic)
    render_json_dump(DiscourseSolved::AcceptedAnswersHelper.serialize(topic, guardian))
  end

  def accept
    DiscourseSolved::AcceptAnswer.call(params: { post_id: params[:id] }, guardian:) do
      on_success do |topic:|
        render_json_dump(DiscourseSolved::AcceptedAnswersHelper.serialize(topic.reload, guardian))
      end
      on_model_not_found(:post) { raise Discourse::NotFound }
      on_model_not_found(:topic) { raise Discourse::NotFound }
      on_failed_policy(:can_accept_answer) { raise Discourse::InvalidAccess }
      on_model_errors(:solved_topic) do |model|
        render_json_error(model, type: :record_invalid, status: 422)
      end
      on_model_errors(:topic_answer) do |model|
        render_json_error(model, type: :record_invalid, status: 422)
      end
      on_failed_contract do |contract|
        render json: failed_json.merge(errors: contract.errors.full_messages), status: :bad_request
      end
      on_failure { render json: failed_json, status: :unprocessable_entity }
    end
  end

  def unaccept
    DiscourseSolved::UnacceptAnswer.call(params: { post_id: params[:id] }, guardian:) do
      on_success do |topic:|
        render_json_dump(DiscourseSolved::AcceptedAnswersHelper.serialize(topic.reload, guardian))
      end
      on_model_not_found(:post) { raise Discourse::NotFound }
      on_model_not_found(:topic) { raise Discourse::NotFound }
      on_failed_policy(:can_unaccept_answer) { raise Discourse::InvalidAccess }
      on_failed_contract do |contract|
        render json: failed_json.merge(errors: contract.errors.full_messages), status: :bad_request
      end
      on_failure { render json: failed_json, status: :unprocessable_entity }
    end
  end

  private

  def limit_accepts
    return if current_user.staff?
    run_rate_limiter =
      DiscoursePluginRegistry.apply_modifier(
        :solved_answers_controller_run_rate_limiter,
        true,
        current_user,
      )
    return if !run_rate_limiter
    RateLimiter.new(nil, "accept-hr-#{current_user.id}", 20, 1.hour).performed!
    RateLimiter.new(nil, "accept-min-#{current_user.id}", 4, 30.seconds).performed!
  end
end
