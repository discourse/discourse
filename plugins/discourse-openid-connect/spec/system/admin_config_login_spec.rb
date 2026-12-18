# frozen_string_literal: true

describe "Admin Config Login and Authentication OIDC tab" do
  fab!(:current_user, :admin)

  let(:admin_login_page) { PageObjects::Pages::AdminLoginAndAuthentication.new }
  let(:command_center) { PageObjects::Modals::CommandCenter.new }

  before { sign_in(current_user) }

  it "shows the login and authentication tabs and allows navigating to the oidc tab" do
    admin_login_page.visit

    admin_login_page.click_tab("discourseconnect")
    expect(admin_login_page).to have_setting("enable_discourse_connect")

    admin_login_page.click_tab("oidc")
    expect(admin_login_page).to have_setting("openid_connect_enabled")
  end

  it "finds the tab via admin search" do
    visit "/admin"
    expect(page).to have_css(".admin-home")
    send_keys([SystemHelpers::PLATFORM_KEY_MODIFIER, "/"])
    command_center.fill_query("openid connect")
    find(
      ".command-center-modal [data-command-id='admin:feature:login-and-authentication/single-sign-on/openid-connect']",
    ).click

    expect(page).to have_current_path(
      "/admin/features/login-and-authentication/single-sign-on/openid-connect",
    )
  end
end
