# frozen_string_literal: true

RSpec.describe DiscourseSolved::AdminDashboardSupportController do
  fab!(:admin)
  fab!(:moderator)
  fab!(:user)
  fab!(:support_category, :category)

  before do
    SiteSetting.solved_enabled = true
    support_category.custom_fields[DiscourseSolved::ENABLE_ACCEPTED_ANSWERS_CUSTOM_FIELD] = "true"
    support_category.save!
  end

  describe "#index" do
    # parity: plugin-solved.dashboard.support.api.returns-support-section-payload
    it "returns the support section payload for an admin" do
      sign_in(admin)

      get "/admin/plugins/solved/dashboard-support.json"

      expect(response.status).to eq(200)
      expect(response.parsed_body.keys).to include(
        "kpis",
        "topic_outcomes",
        "whos_answering",
        "response_time_distribution",
        "category_options",
        "category_ids",
      )
    end

    # parity: plugin-solved.dashboard.support.api.accepts-category-filter
    it "accepts a category filter" do
      sign_in(admin)

      get "/admin/plugins/solved/dashboard-support.json",
          params: {
            category_ids: [support_category.id],
          }

      expect(response.status).to eq(200)
      expect(response.parsed_body["category_ids"]).to eq([support_category.id])
    end

    # parity: plugin-solved.dashboard.support.api.accepts-multiple-categories-comma-separated
    it "accepts multiple categories in a comma-separated string" do
      sign_in(admin)
      other_support_category = Fabricate(:category)
      other_support_category.custom_fields[
        DiscourseSolved::ENABLE_ACCEPTED_ANSWERS_CUSTOM_FIELD
      ] = "true"
      other_support_category.save!

      get "/admin/plugins/solved/dashboard-support.json",
          params: {
            category_ids: "#{support_category.id},#{other_support_category.id}",
          }

      expect(response.status).to eq(200)
      expect(response.parsed_body["category_ids"]).to contain_exactly(
        support_category.id,
        other_support_category.id,
      )
    end

    # parity: plugin-solved.dashboard.support.api.available-moderators
    it "is available to moderators" do
      sign_in(moderator)

      get "/admin/plugins/solved/dashboard-support.json"

      expect(response.status).to eq(200)
    end

    # parity: plugin-solved.dashboard.support.api.not-routable-regular-user
    it "is not routable for a regular user" do
      sign_in(user)

      get "/admin/plugins/solved/dashboard-support.json"

      expect(response.status).to eq(404)
    end

    # parity: plugin-solved.dashboard.support.api.not-routable-anonymous-users
    it "is not routable for anonymous users" do
      get "/admin/plugins/solved/dashboard-support.json"

      expect(response.status).to eq(404)
    end
  end
end
