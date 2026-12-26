# frozen_string_literal: true

RSpec.describe WizardController do
  context "when wizard is enabled" do
    before { SiteSetting.wizard_enabled = true }

    # parity: wizard.access.anonymous
    it "needs you to be logged in" do
      get "/wizard.json"
      expect(response.status).to eq(403)

      get "/wizard"
      # for whatever reason, no access is 404
      # we may want to revisit this at some point and make it 403
      expect(response.status).to eq(404)
    end

    # parity: wizard.access.admin-only
    it "raises an error if you aren't an admin" do
      sign_in(Fabricate(:moderator))
      get "/wizard.json"
      expect(response).to be_forbidden
    end

    # parity: wizard.access.disabled
    it "raises an error if the wizard is disabled" do
      SiteSetting.wizard_enabled = false
      sign_in(Fabricate(:admin))
      get "/wizard.json"
      expect(response).to be_forbidden
    end

    # parity: wizard.access.admin
    it "renders the wizard if you are an admin" do
      sign_in(Fabricate(:admin))
      get "/wizard.json"
      expect(response.status).to eq(200)
    end

    it "returns JSON when the mime type is appropriate" do
      sign_in(Fabricate(:admin))
      get "/wizard.json"
      expect(response.status).to eq(200)
      expect(response.parsed_body.has_key?("wizard")).to eq(true)
    end
  end
end
