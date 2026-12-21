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
end
