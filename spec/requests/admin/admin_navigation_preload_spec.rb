# frozen_string_literal: true

RSpec.describe AdminNavigationPreload do
  fab!(:admin)
  fab!(:moderator)
  fab!(:user)

  let(:keys) { %w[adminIa adminFeatures adminTabSettings] }

  def preloaded
    element = Nokogiri::HTML5.fragment(response.body).css("script#data-preloaded").first
    element ? JSON.parse(element.text).transform_values { JSON.parse(_1) } : {}
  end

  context "when the new admin navigation is off" do
    it "doesn't preload it, even for admins" do
      AdminFeatureData.expects(:as_json).never
      sign_in(admin)

      get "/admin"

      expect(response.status).to eq(200)
      expect(preloaded.keys).to include("currentUser")
      expect(preloaded.keys & keys).to eq([])
    end
  end

  context "when the new admin navigation is on" do
    before { SiteSetting.admin_new_navigation = true }

    it "preloads it on an admin page's first load" do
      sign_in(admin)

      get "/admin"

      expect(response.status).to eq(200)
      expect(preloaded.slice(*keys)).to eq(AdminFeatureData.as_json(admin.guardian).as_json)
      features = preloaded.dig("adminIa", "features").map { _1["item"]["id"] }
      expect(features).to include("backups")
    end

    it "leaves the dashboard out of Home's first load" do
      sign_in(admin)

      get "/admin"

      expect(preloaded.keys).not_to include("adminDashboard")
    end

    it "preloads moderators only what they can use" do
      sign_in(moderator)

      get "/admin/dashboard"

      expect(response.status).to eq(200)
      expect(preloaded.slice(*keys)).to eq(AdminFeatureData.as_json(moderator.guardian).as_json)
      features = preloaded.dig("adminIa", "features").map { _1["item"]["id"] }
      expect(features).to include("review")
      expect(features).not_to include("backups")
    end

    it "doesn't preload it for other users" do
      AdminFeatureData.expects(:as_json).never
      sign_in(user)

      get "/admin"

      expect(response.status).to eq(403)
      expect(preloaded.keys & keys).to eq([])
    end

    it "doesn't preload it in JSON responses" do
      AdminFeatureData.expects(:as_json).never
      sign_in(admin)

      get "/admin/dashboard.json"

      expect(response.status).to eq(200)
    end
  end
end
