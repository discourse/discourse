# frozen_string_literal: true

describe "Old Automation admin URLs" do
  fab!(:admin)

  before do
    enable_current_plugin
    sign_in(admin)
  end

  after { AdminRedirects.reset! }

  it "redirects the plugin's settings page to Automations" do
    get "/admin/plugins/automation/settings"

    expect(response).to redirect_permanently_to("/admin/features/community/automation/automations")
  end
end
