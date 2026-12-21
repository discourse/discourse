# frozen_string_literal: true

describe "Old Automation admin URLs" do
  fab!(:admin)
  fab!(:moderator)

  before { enable_current_plugin }

  after { AdminRedirects.reset! }

  it "sends Automation's old feature URLs to its plugin page (it has no place in the navigation)" do
    sign_in(admin)

    get "/admin/features/automation/automations"

    expect(response).to redirect_permanently_to("/admin/plugins/automation")
  end

  it "leaves moderators on the old URL, which the app sends Home, not to the admin-only plugin page" do
    sign_in(moderator)

    get "/admin/features/automation"

    expect(response.status).to eq(200)
  end
end
