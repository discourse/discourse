# frozen_string_literal: true

# Today's admin with every bundled plugin and every non-conceptual upcoming change on.
# Core CI runs without plugins (LOAD_PLUGINS=0), so plugin examples only run with LOAD_PLUGINS=1.
RSpec.describe "Admin access with everything on" do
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

  def statuses(viewer, paths)
    viewer ? sign_in(viewer) : sign_out
    paths.index_with do |path|
      get path
      # With the new admin navigation on, an old URL whose page is now a
      # feature tab opens it there (AdminRedirects).
      if response.status == 301 && response.location == AdminRedirects.page_target_for(path)
        get response.location
      end
      response.status
    end
  end

  def needs_plugins
    skip("needs LOAD_PLUGINS=1") if Discourse.plugins.empty?
  end

  # parity: everything-on.state
  it "turns on every plugin and every non-conceptual upcoming change" do
    expect(enable_everything).to eq([])
    expect(Discourse.plugins.select { |plugin| !plugin.enabled? }.map(&:name)).to eq([])

    off = SiteSetting.upcoming_change_site_settings.reject { |name| SiteSetting.public_send(name) }
    expect(off.map { |name| UpcomingChanges.change_status(name) }.uniq).to eq([:conceptual])
  end

  # parity: everything-on.sidebar.plugin-links
  it "gives every bundled plugin a Plugins sidebar link, most of them only a settings page" do
    needs_plugins
    routes = Discourse.visible_plugins.filter_map(&:full_admin_route)

    expect(routes.reject { |route| route[:auto_generated] }.map { |route| route[:location] }).to eq(
      %w[
        automation
        blog
        chat
        discourse-adplugin
        discourse-ai
        discourse-captcha
        discourse-chat-integration
        discourse-data-explorer
        discourse-events
        discourse-gamification
        discourse-patreon
        discourse-rss-polling
        discourse-subscriptions
        discourse-workflows
        live
      ],
    )
    expect(routes.count { |route| route[:auto_generated] }).to eq(28)
  end

  # parity: everything-on.sidebar.login-plugin-tabs
  it "adds the OAuth2 and OpenID Connect tabs to Login & authentication" do
    needs_plugins
    expect(DiscoursePluginRegistry.admin_config_login_routes.to_a).to eq(%w[oauth2 oidc])
  end

  # parity: everything-on.access.sidebar-pages.admin
  it "serves admins every sidebar page, plugin page and login plugin tab" do
    pages = staff_pages + admin_only_pages
    expect(statuses(admin, pages)).to eq(pages.index_with(200))
  end

  # parity: everything-on.access.sidebar-pages.moderator
  it "serves moderators the staff pages and every plugin page shell, and 404s admin-only pages" do
    expect(statuses(moderator, staff_pages)).to eq(staff_pages.index_with(200))
    expect(statuses(moderator, admin_only_pages)).to eq(admin_only_pages.index_with(404))
  end

  # parity: everything-on.access.sidebar-pages.non-staff
  it "hides every page from users and anonymous visitors except the Data Explorer shell" do
    pages = staff_pages + admin_only_pages
    # The dashboard's route has no staff constraint, so its controller refuses instead.
    expected = pages.index_with(404).merge("/admin" => 403)
    # The Data Explorer engine route renders the app shell before its admin check.
    data_explorer = "/admin/plugins/discourse-data-explorer"
    expected[data_explorer] = 200 if expected.key?(data_explorer)

    expect(statuses(user, pages)).to eq(expected)
    expect(statuses(nil, pages)).to eq(expected)
  end
end
