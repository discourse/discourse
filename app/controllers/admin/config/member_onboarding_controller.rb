# frozen_string_literal: true

class Admin::Config::MemberOnboardingController < Admin::AdminController
  def show
    raise Discourse::NotFound if !SiteSetting.enable_member_onboarding

    respond_to do |format|
      format.json { render_checklist(MemberOnboarding::Checklist.load) }
      format.html { render "default/empty" }
    end
  end

  def update
    MemberOnboarding::UpdateChecklist.call(service_params) do
      on_success { |checklist:| render_checklist(checklist) }
      on_failed_policy(:member_onboarding_enabled) { raise Discourse::NotFound }
      on_failed_policy(:can_configure_checklist) { raise Discourse::InvalidAccess }
      on_failed_policy(:items_exist) { raise Discourse::InvalidParameters.new(:items) }
      on_failed_policy(:revision_matches) do
        render_json_error(I18n.t("member_onboarding.checklist_conflict"), status: :conflict)
      end
      on_failed_contract do |contract|
        render(json: failed_json.merge(errors: contract.errors.full_messages), status: :bad_request)
      end
      on_failure { render(json: failed_json, status: :unprocessable_entity) }
    end
  end

  private

  def render_checklist(checklist)
    render_serialized(checklist, MemberOnboarding::ChecklistSerializer, root: false)
  end
end
