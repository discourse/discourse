# frozen_string_literal: true

RSpec.describe "Admin site settings with dependents" do
  fab!(:admin)

  before { sign_in(admin) }

  # parity: settings.depends-on.dependents-kept
  it "keeps a dependent's saved value while its parent is off and after it is back on" do
    SiteSetting.enable_form_templates = true
    SiteSetting.max_form_template_title_length = 42

    put "/admin/site_settings/enable_form_templates.json", params: { enable_form_templates: false }
    expect(SiteSetting.enable_form_templates).to eq(false)
    expect(SiteSetting.max_form_template_title_length).to eq(42)

    put "/admin/site_settings/enable_form_templates.json", params: { enable_form_templates: true }
    expect(SiteSetting.enable_form_templates).to eq(true)
    expect(SiteSetting.max_form_template_title_length).to eq(42)
  end
end
