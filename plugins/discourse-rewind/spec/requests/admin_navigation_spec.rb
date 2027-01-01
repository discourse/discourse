# frozen_string_literal: true

RSpec.describe "Rewind in the new admin navigation" do
  fab!(:admin)

  before do
    SiteSetting.admin_new_navigation = true
    sign_in(admin)
  end

  after { AdminRedirects.reset! }

  it "is a tab of Cake day's Anniversaries, after Cake day" do
    features = AdminFeatureData.as_json(admin.guardian)["adminIa"]["features"]
    anniversaries = features.find { _1["item"]["id"] == "anniversaries" }

    expect(anniversaries["tabs"].map { _1["id"] }).to eq(%w[cake-day rewind])
    expect(anniversaries["tabs"].last).to include(
      "upcomingChange" => "discourse_rewind_enabled",
      "plugin" => "discourse-rewind",
    )
    expect(features.map { _1["item"]["id"] }).not_to include("rewind")
  end

  it "sends Rewind's old pages to its tab" do
    %w[
      /admin/plugins/discourse-rewind
      /admin/plugins/discourse-rewind/settings
      /admin/features/community/rewind
      /admin/features/community/rewind/settings
    ].each do |path|
      get path
      expect(response.status).to eq(301), path
      expect(response.location).to end_with("/admin/features/community/anniversaries/rewind")
    end
  end
end
