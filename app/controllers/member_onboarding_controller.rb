# frozen_string_literal: true

class MemberOnboardingController < ApplicationController
  requires_login

  def update
    MemberOnboarding::UpdateProgress.call(service_params) do
      on_success do |checklist:|
        render_serialized(checklist, MemberOnboarding::MemberChecklistSerializer, root: false)
      end
      on_failed_policy(:member_onboarding_enabled) { raise Discourse::NotFound }
      on_failed_policy(:items_exist) { raise Discourse::InvalidParameters.new(:item_id) }
      on_failed_contract do |contract|
        render(json: failed_json.merge(errors: contract.errors.full_messages), status: :bad_request)
      end
      on_failure { render(json: failed_json, status: :unprocessable_entity) }
    end
  end
end
