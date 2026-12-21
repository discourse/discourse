# frozen_string_literal: true

describe "Admin Ads settings" do
  fab!(:admin)

  before do
    enable_current_plugin
    SiteSetting.admin_new_navigation = true
    sign_in(admin)
  end

  it "saves an ad network's setting from its tab, with a card per ad slot" do
    visit("/admin/features/monetization/ads/dfp-gam")
    expect(page).to have_css("[data-group='post_bottom'] [data-name='dfp_nth_post_code']")

    find("[data-group='ad_network_setup'] input[name='dfp_publisher_id']").fill_in(with: "1234")
    find(".d-floating-control-bar .btn-primary").click

    expect(page).to have_no_css(".d-floating-control-bar")
    expect(SiteSetting.dfp_publisher_id).to eq("1234")
  end
end
