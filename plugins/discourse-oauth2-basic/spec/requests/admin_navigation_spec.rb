# frozen_string_literal: true

RSpec.describe "OAuth2 in the new admin navigation" do
  fab!(:admin)

  let(:page_url) { "/admin/config/login-and-authentication/oauth2" }

  before do
    enable_current_plugin
    SiteSetting.admin_new_navigation = true
    sign_in(admin)
  end

  after { AdminRedirects.reset! }

  it "has a simple form tab in its cards, which today's page opens" do
    tab =
      AdminFeatureData.as_json(admin.guardian)["adminIa"]["features"].find do
        _1["item"]["id"] == "single-sign-on"
      end[
        "tabs"
      ].find { _1["id"] == "oauth2" }
    expect(tab).not_to have_key("route")
    expect(tab).to include("hasSettings" => true, "toggleSetting" => "oauth2_enabled")
    expect(tab["groups"].map { _1["id"] }).to eq(%w[credentials provider login_button])

    get page_url

    expect(response.status).to eq(301)
    expect(response.location).to end_with(
      "/admin/features/login-and-authentication/single-sign-on/oauth2",
    )
  end

  it "leaves today's page while the new admin navigation is off" do
    SiteSetting.admin_new_navigation = false

    get page_url

    expect(response.status).to eq(200)
  end
end
