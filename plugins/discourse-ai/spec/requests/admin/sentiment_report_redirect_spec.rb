# frozen_string_literal: true

RSpec.describe "The sentiment report's old URL" do
  fab!(:admin)
  fab!(:moderator)

  before { enable_current_plugin }
  after { AdminRedirects.reset! }

  context "when the new admin navigation is on" do
    before do
      SiteSetting.admin_new_navigation = true
      AdminRedirects.reset!
    end

    it "opens the report's page, which its own feature's tab shows" do
      sign_in(admin)
      get "/admin/reports/sentiment_analysis?mode=table"

      expect(response.status).to eq(301)
      expect(response.location).to eq(
        "/admin/features/analytics/reports/reports/sentiment_analysis?mode=table",
      )
    end

    it "opens the report's page for moderators too" do
      sign_in(moderator)
      get "/admin/reports/sentiment_analysis"

      expect(response.status).to eq(301)
      expect(response.location).to eq(
        "/admin/features/analytics/reports/reports/sentiment_analysis",
      )
    end
  end

  it "keeps today's page while the new admin navigation is off" do
    sign_in(admin)
    get "/admin/reports/sentiment_analysis"

    expect(response.status).to eq(200)
  end
end
