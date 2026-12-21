# frozen_string_literal: true

RSpec.describe "Ads in the new admin navigation" do
  fab!(:admin)

  before do
    enable_current_plugin
    SiteSetting.admin_new_navigation = true
    sign_in(admin)
  end

  after { AdminRedirects.reset! }

  it "has a General tab and a tab per ad network, each network's slots in their own cards" do
    features = AdminFeatureData.as_json(admin.guardian)["adminIa"]["features"]
    tabs = features.find { _1["item"]["id"] == "ads" }["tabs"].index_by { _1["id"] }

    expect(tabs.keys).to eq(%w[general house-ads adsense dfp-gam amazon adbutler carbon-ads])
    expect(tabs.values_at(*%w[general adsense dfp-gam amazon adbutler carbon-ads])).to all(
      include("hasSettings" => true),
    )
    expect(tabs["amazon"]["groups"].map { _1["id"] }).to eq(
      %w[
        ad_network_setup
        above_site_header
        topic_list_top
        topic_above_post_stream
        topic_above_suggested
        post_bottom
      ],
    )
    expect(SiteSetting.admin_tab_settings).to include(
      "ads/general" => include("common" => include("no_ads_for_categories", "ads_txt")),
      "ads/dfp-gam" => include("common" => include("dfp_publisher_id", "dfp_nth_post_code")),
    )
    expect(SiteSetting.admin_tab_settings).not_to have_key("ads/ad-slots")
  end

  it "sends the old Ad slots tab to General" do
    get "/admin/features/monetization/ads/ad-slots"

    expect(response.status).to eq(301)
    expect(response.location).to end_with("/admin/features/monetization/ads/general")
  end
end
