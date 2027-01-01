# frozen_string_literal: true

describe "Composer › Formatting in the new admin navigation" do
  fab!(:admin)

  before do
    SiteSetting.admin_new_navigation = true
    sign_in(admin)
  end

  it "switches the formatting plugins on in its form, not on the Advanced tab" do
    visit("/admin/features/community/composer/formatting")

    expect(page).to have_css(".admin-settings-form [data-name='details_enabled']")

    visit("/admin/features/community/composer/advanced")

    expect(page).to have_css(".admin-feature-tab[data-tab-id='advanced']")
    expect(page).to have_no_css("[data-setting='details_enabled']")
  end
end
