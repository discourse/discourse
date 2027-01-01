# frozen_string_literal: true

describe "Admin Config Login and Authentication OAuth2 tab" do
  fab!(:current_user, :admin)

  let(:admin_login_page) { PageObjects::Pages::AdminLoginAndAuthentication.new }
  let(:search_modal) { PageObjects::Modals::AdminSearch.new }
  let(:sidebar) { PageObjects::Components::NavigationMenu::Sidebar.new }

  before { sign_in(current_user) }

  # parity: everything-on.login-plugin-tabs.oauth2
  it "shows the login and authentication tabs and allows navigating to the oauth2 tab" do
    admin_login_page.visit

    admin_login_page.click_tab("discourseconnect")
    expect(admin_login_page).to have_setting("enable_discourse_connect")

    admin_login_page.click_tab("oauth2")
    expect(admin_login_page).to have_setting("oauth2_enabled")
  end

  it "finds the tab via admin search" do
    SiteSetting.enable_command_center = false
    visit "/admin"
    sidebar.click_search_input
    search_modal.search("oauth2")
    search_modal.find_result("page", 0).click

    expect(page).to have_current_path("/admin/config/login-and-authentication/oauth2")
  end

  describe "in the Login and authentication › Single sign-on › OAuth2 tab" do
    before { SiteSetting.admin_new_navigation = true }

    it "edits the settings as a simple form, and today's URL opens the tab" do
      admin_login_page.visit("oauth2")

      expect(page).to have_current_path(
        "/admin/features/login-and-authentication/single-sign-on/oauth2",
      )
      expect(page).to have_no_css(".admin-feature-tab__page")
      expect(page).to have_css(
        ".admin-settings-form [data-group='credentials'] .admin-config-area-card__title",
        text: "Credentials",
      )
      expect(page).to have_css(
        ".admin-settings-form [data-group='provider'] [data-name='oauth2_token_url']",
      )

      find(
        ".admin-settings-form [data-group='credentials'] input[name='oauth2_client_id']",
      ).fill_in(with: "my-client")
      find(".d-floating-control-bar .btn-primary").click

      expect(page).to have_no_css(".d-floating-control-bar")
      expect(SiteSetting.oauth2_client_id).to eq("my-client")

      visit "/admin/config/login-and-authentication/oauth2?filter=oauth2_debug_auth"
      expect(page).to have_current_path("/admin/all-settings?filter=oauth2_debug_auth")
    end
  end
end
