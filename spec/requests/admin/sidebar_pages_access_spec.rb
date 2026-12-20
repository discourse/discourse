# frozen_string_literal: true

# One URL per link in today's admin sidebar (ADMIN_NAV_MAP), plus every plugin page and login
# plugin tab, grouped by who the server serves the app shell to. What a page then shows depends
# on its own JSON endpoints. Every bundled plugin and every non-conceptual upcoming change is on;
# core CI runs without plugins (LOAD_PLUGINS=0), so plugin examples only run with LOAD_PLUGINS=1.
# Page loads of retired URLs by staff get a permanent redirect to the page's new home
# (AdminRedirects); that page's own access rules then apply.
RSpec.describe "Admin sidebar pages access" do
  include_context "with everything on"

  fab!(:admin)
  fab!(:moderator)
  fab!(:user)

  let(:plugin_pages) do
    Discourse
      .visible_plugins
      .select { |plugin| plugin.enabled? && plugin.full_admin_route }
      .map { |plugin| "/admin/plugins/#{plugin.full_admin_route[:location]}" }
  end
  let(:login_plugin_tabs) do
    DiscoursePluginRegistry.admin_config_login_routes.map do |route|
      "/admin/config/login-and-authentication/#{route}"
    end
  end
  let(:staff_pages) { AdminSidebarPages::STAFF + plugin_pages + login_plugin_tabs }
  let(:admin_only_pages) { AdminSidebarPages::ADMIN_ONLY }

  # The app sends moderators back from the admin-only features.
  let(:feature_pages) do
    %w[
      /admin/features
      /admin/features/people
      /admin/features/members/users
      /admin/features/members/users/all-users
      /admin/features/appearance/branding/logo
      /admin/history
      /admin/all-settings
      /admin/recent-changes
      /admin/dashboard
    ]
  end

  def statuses(viewer, paths, follow: true)
    viewer ? sign_in(viewer) : sign_out
    paths.index_with do |path|
      get path
      get response.location if follow && response.status == 301
      response.status
    end
  end

  def needs_plugins
    skip("needs LOAD_PLUGINS=1") if Discourse.plugins.empty?
  end

  # parity: everything-on.state
  it "turns on every plugin and every non-conceptual upcoming change" do
    expect(enable_everything).to eq([])
    expect(bundled_plugins.reject(&:enabled?).map(&:name)).to eq([])
    off = bundled_upcoming_changes.reject { |name| SiteSetting.public_send(name) }
    expect(off.reject { |name| UpcomingChanges.change_status(name).to_s == "conceptual" }).to eq([])
  end

  # parity: everything-on.sidebar.plugin-links
  it "links bundled plugins in the Plugins sidebar, most of them to only a settings page" do
    needs_plugins
    routes = bundled_plugins.select(&:visible?).filter_map(&:full_admin_route)

    expect(routes.count { |route| route[:auto_generated] }).to be > routes.size / 2
    expect(plugin_pages).to include(*routes.map { |route| "/admin/plugins/#{route[:location]}" })
  end

  # parity: everything-on.sidebar.login-plugin-tabs
  it "adds the OAuth2 and OpenID Connect tabs to Login & authentication" do
    needs_plugins
    expect(DiscoursePluginRegistry.admin_config_login_routes.to_a).to include("oauth2", "oidc")
  end

  # parity: access.pages.moderator
  # parity: everything-on.access.sidebar-pages.moderator
  it "serves moderators the staff pages and every plugin page shell, not the admin-only pages" do
    expect(statuses(moderator, staff_pages)).to eq(staff_pages.index_with(200))
    expect(statuses(moderator, admin_only_pages, follow: false).values.uniq - [301, 404]).to eq([])
  end

  # parity: access.pages.admin
  # parity: everything-on.access.sidebar-pages.admin
  it "serves admins every sidebar page, plugin page and login plugin tab" do
    pages = staff_pages + admin_only_pages
    expect(statuses(admin, pages)).to eq(pages.index_with(200))
  end

  # parity: access.pages.non-staff
  # parity: everything-on.access.sidebar-pages.non-staff
  it "hides every page from users and anonymous visitors except the Data Explorer shell" do
    pages = staff_pages + admin_only_pages
    expected = pages.index_with(404)
    # The Data Explorer engine route renders the app shell before its admin check.
    data_explorer = "/admin/plugins/discourse-data-explorer"
    expected[data_explorer] = 200 if expected.key?(data_explorer)

    expect(statuses(user, pages)).to eq(expected)
    expect(statuses(nil, pages)).to eq(expected)
  end

  it "serves the new navigation's pages to staff only" do
    expect(statuses(admin, feature_pages)).to eq(feature_pages.index_with(200))
    expect(statuses(moderator, feature_pages)).to eq(feature_pages.index_with(200))
    expect(statuses(user, feature_pages)).to eq(feature_pages.index_with(404))
    expect(statuses(nil, feature_pages)).to eq(feature_pages.index_with(404))
  end
end
