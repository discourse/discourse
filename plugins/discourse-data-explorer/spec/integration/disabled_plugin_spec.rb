# frozen_string_literal: true

RSpec.describe "Data Explorer when disabled" do
  context "when signed in as an admin" do
    fab!(:admin)

    before do
      sign_in(admin)
      SiteSetting.data_explorer_enabled = false
    end

    it "denies every request" do
      get "/admin/plugins/discourse-data-explorer/queries.json"
      expect(response.status).to eq(404)

      get "/admin/plugins/discourse-data-explorer/schema.json"
      expect(response.status).to eq(404)

      get "/admin/plugins/discourse-data-explorer/queries/3.json"
      expect(response.status).to eq(404)

      post "/admin/plugins/discourse-data-explorer/queries.json", params: { id: 3 }
      expect(response.status).to eq(404)

      post "/admin/plugins/discourse-data-explorer/queries/3/run.json"
      expect(response.status).to eq(404)

      put "/admin/plugins/discourse-data-explorer/queries/3.json"
      expect(response.status).to eq(404)

      delete "/admin/plugins/discourse-data-explorer/queries/3.json"
      expect(response.status).to eq(404)
    end
  end

  context "when signed in as a regular user" do
    fab!(:user)

    before do
      sign_in(user)
      SiteSetting.data_explorer_enabled = false
    end

    it "denies every request" do
      get "/g/1/reports.json"
      expect(response.status).to eq(404)

      get "/g/1/reports/1.json"
      expect(response.status).to eq(404)

      post "/g/1/reports/1/run.json"
      expect(response.status).to eq(404)
    end
  end
end
