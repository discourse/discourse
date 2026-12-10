# frozen_string_literal: true

RSpec.describe "Documentation site settings" do
  fab!(:admin)

  it "shows the renamed settings with their descriptions" do
    SiteSetting.documentation_enabled = true
    sign_in(admin)

    visit "/admin/plugins/documentation/settings"

    expect(page).to have_css(
      '[data-setting="documentation_docs_legacy_enabled"]',
      text: "Enable redirects for old Docs Plugin URLs.",
    )
    expect(page).to have_css(
      '[data-setting="documentation_homepage"]',
      text: "the old Docs homepage redirects to this address.",
    )
  end
end
