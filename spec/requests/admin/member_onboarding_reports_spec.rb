# frozen_string_literal: true

RSpec.describe Admin::ReportsController do
  fab!(:admin)
  fab!(:user)

  before { SiteSetting.enable_member_onboarding = true }

  describe "#show" do
    it "serves the member onboarding reports to administrators" do
      MemberOnboarding::UpdateProgress.call(params: { seen: true }, guardian: user.guardian)
      sign_in(admin)

      get "/admin/reports/member_onboarding.json"

      expect(response.status).to eq(200)
      expect(response.parsed_body["report"]["data"]).to include(
        "activity" => I18n.t("reports.member_onboarding.metrics.seen"),
        "count" => 1,
      )
      expect(response.parsed_body["report"]["totals_for_sample"]).to eq(false)

      get "/admin/reports/member_onboarding_items.json"

      expect(response.status).to eq(200)
      expect(response.parsed_body["report"]["data"].size).to eq(3)
    end

    it "denies members and anonymous visitors" do
      get "/admin/reports/member_onboarding.json"
      expect(response.status).to eq(404)

      sign_in(user)
      get "/admin/reports/member_onboarding.json"
      expect(response.status).to eq(404)
    end

    it "hides the reports when member onboarding is disabled" do
      SiteSetting.enable_member_onboarding = false
      sign_in(admin)

      %w[member_onboarding member_onboarding_items].each do |type|
        get "/admin/reports/#{type}.json"
        expect(response.status).to eq(404)
      end
    end
  end
end
