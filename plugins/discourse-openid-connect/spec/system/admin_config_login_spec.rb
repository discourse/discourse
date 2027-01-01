# frozen_string_literal: true

describe "Admin Config Login and Authentication OIDC tab" do
  fab!(:current_user, :admin)

  let(:admin_login_page) { PageObjects::Pages::AdminLoginAndAuthentication.new }
  let(:search_modal) { PageObjects::Modals::AdminSearch.new }
  let(:sidebar) { PageObjects::Components::NavigationMenu::Sidebar.new }

  before { sign_in(current_user) }

  # parity: everything-on.login-plugin-tabs.oidc
  it "shows the login and authentication tabs and allows navigating to the oidc tab" do
    admin_login_page.visit

    admin_login_page.click_tab("discourseconnect")
    expect(admin_login_page).to have_setting("enable_discourse_connect")

    admin_login_page.click_tab("oidc")
    expect(admin_login_page).to have_setting("openid_connect_enabled")
  end

  it "finds the tab via admin search" do
    SiteSetting.enable_command_center = false
    visit "/admin"
    sidebar.click_search_input
    search_modal.search("oidc")
    search_modal.find_result("page", 0).click

    expect(page).to have_current_path("/admin/config/login-and-authentication/oidc")
  end

  describe "in the Login and authentication › Single sign-on › OpenID Connect tab" do
    before { SiteSetting.admin_new_navigation = true }

    it "edits the settings as a simple form, and today's URL opens the tab" do
      admin_login_page.visit("oidc")

      expect(page).to have_current_path(
        "/admin/features/login-and-authentication/single-sign-on/openid-connect",
      )
      expect(page).to have_no_css(".admin-feature-tab__page")
      expect(page).to have_css(
        ".admin-settings-form [data-group='provider'] .admin-config-area-card__title",
        text: "Provider",
      )
      expect(page).to have_css(
        ".admin-settings-form [data-group='provider'] [data-name='openid_connect_discovery_document']",
      )
      expect(page).to have_css(
        ".admin-settings-form [data-group='credentials'] .admin-config-area-card__title",
        text: "Credentials",
      )

      find(
        ".admin-settings-form [data-group='credentials'] input[name='openid_connect_client_id']",
      ).fill_in(with: "my-client")
      find(".d-floating-control-bar .btn-primary").click

      expect(page).to have_no_css(".d-floating-control-bar")
      expect(SiteSetting.openid_connect_client_id).to eq("my-client")

      visit "/admin/config/login-and-authentication/oidc?filter=openid_connect_verbose_logging"
      expect(page).to have_current_path("/admin/all-settings?filter=openid_connect_verbose_logging")
    end
  end
end
