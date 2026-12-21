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

  it "adds a category's DFP targeting from the DFP / GAM tab, which stands in for today's page" do
    category = Fabricate(:category)
    visit("/admin/plugins/discourse-adplugin/dfp-settings")

    expect(page).to have_current_path("/admin/features/monetization/ads/dfp-gam")
    expect(page).to have_no_css(".admin-feature-tab__page")
    within(".discourse-adplugin__dfp-category-targeting") do
      find(".admin-config-area-empty-list__cta-button").click
    end
    form = PageObjects::Components::FormKit.new(".dfp-category-setting-form .form-kit")
    chooser = PageObjects::Components::SelectKit.new(".dfp-category-setting-form .category-chooser")
    chooser.expand
    chooser.select_row_by_value(category.id)
    form.field("gam_adunit").fill_in("/6355419/Travel")
    form.submit

    expect(page).to have_current_path("/admin/features/monetization/ads/dfp-gam")
    expect(page).to have_css("[data-name='dfp_publisher_id']")
    expect(page).to have_css(".dfp-category-settings__row", text: "/6355419/Travel")
  end
end
