# frozen_string_literal: true

RSpec.describe "Cake day in the new admin navigation" do
  fab!(:admin)

  before do
    SiteSetting.admin_new_navigation = true
    sign_in(admin)
  end

  after { AdminRedirects.reset! }

  it "lists Cake day's settings on its tab, switched by cakeday_enabled" do
    features = AdminFeatureData.as_json(admin.guardian)["adminIa"]["features"]
    cake_day = features.find { _1["item"]["id"] == "anniversaries" }["tabs"].first

    expect(cake_day).to include(
      "id" => "cake-day",
      "toggleSetting" => "cakeday_enabled",
      "hasSettings" => true,
    )
    expect(SiteSetting.admin_tab_settings["anniversaries/cake-day"]["common"]).to include(
      "cakeday_emoji",
      "cakeday_birthday_enabled",
    )
  end

  it "sends Cake day's plugin pages to its tab" do
    %w[/admin/plugins/discourse-cakeday /admin/plugins/discourse-cakeday/settings].each do |path|
      get path
      expect(response.status).to eq(301), path
      expect(response.location).to end_with("/admin/features/community/anniversaries/cake-day")
    end
  end
end
