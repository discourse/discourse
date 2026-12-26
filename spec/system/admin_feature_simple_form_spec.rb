# frozen_string_literal: true

describe "Admin feature tab simple form" do
  fab!(:admin)

  before do
    SiteSetting.admin_new_navigation = true
    sign_in(admin)
  end

  it "saves the tab's settings from the Save bar" do
    visit("/admin/features/site/about-your-site/community")

    form = find(".admin-feature-tab .admin-settings-form")
    form.find("input[name='title']").fill_in(with: "My new forum")
    find(".d-floating-control-bar .btn-primary").click

    expect(page).to have_no_css(".d-floating-control-bar")
    expect(SiteSetting.title).to eq("My new forum")
  end

  it "lists the settings a feature's tabs leave out on its Advanced tab, last" do
    visit("/admin/features/site/notifications/settings")

    expect(page).to have_css(".admin-feature-tab[data-tab-id='settings']")
    expect(page).to have_no_css("[data-setting='notification_consolidation_threshold']")
    expect(page).to have_css(".admin-feature-item__tab[data-tab-id='advanced']")
    expect(all(".admin-feature-item__tab").last["data-tab-id"]).to eq("advanced")

    find(".admin-feature-item__tab[data-tab-id='advanced'] a").click

    expect(page).to have_current_path("/admin/features/site/notifications/advanced")
    expect(page).to have_css(
      ".admin-feature-tab[data-tab-id='advanced'] .row.setting[data-setting='notification_consolidation_threshold']",
    )
    expect(page).to have_no_css(".admin-feature-tab[data-tab-id='advanced'] .admin-settings-form")
  end
end
