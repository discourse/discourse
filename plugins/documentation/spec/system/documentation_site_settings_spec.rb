# frozen_string_literal: true

RSpec.describe "Documentation site settings" do
  fab!(:admin)

  it "shows the renamed settings with their descriptions" do
    SiteSetting.documentation_enabled = true
    sign_in(admin)

    visit "/admin/plugins/documentation/settings"

    expect(page).to have_css(
      '[data-setting="documentation_docs_legacy_enabled"]',
      text: I18n.t("site_settings.documentation_docs_legacy_enabled"),
    )
    expect(page).to have_css(
      '[data-setting="documentation_homepage"]',
      text:
        I18n.t("site_settings.documentation_homepage").sub(
          "{{setting:documentation_docs_legacy_enabled}}",
          SiteSettings::LabelFormatter.humanized_name(:documentation_docs_legacy_enabled),
        ),
    )
  end
end
