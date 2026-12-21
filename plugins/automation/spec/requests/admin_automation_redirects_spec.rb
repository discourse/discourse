# frozen_string_literal: true

describe "Old Automation admin URLs" do
  fab!(:admin)

  before do
    enable_current_plugin
    sign_in(admin)
  end

  after { AdminRedirects.reset! }

  it "sends Automation's old feature URLs to its plugin page (it has no place in the navigation)" do
    get "/admin/features/automation/automations"

    expect(response).to redirect_permanently_to("/admin/plugins/automation")
  end
end
