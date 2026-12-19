# frozen_string_literal: true

RSpec.describe "Admin advanced settings pages" do
  fab!(:admin)
  fab!(:moderator)
  fab!(:user)

  def expect_statuses(path, expected)
    expected.each do |viewer, status|
      sign_in(viewer)
      get path
      expect(response.status).to eq(status), "#{viewer.username}: #{path} got #{response.status}"
    end
  end

  def expect_admin_settings_page(path, target, filter)
    [admin, moderator].each do |staff|
      sign_in(staff)
      get path
      expect(response).to redirect_permanently_to(target)
    end
    expect_statuses(path, user => 404)
    expect_statuses(
      "/admin/config/site_settings.json?#{filter.to_query}",
      admin => 200,
      moderator => 403,
    )
  end

  # parity: developer.access.admin-only
  it "redirects staff from the developer settings page but lists its settings to admins only" do
    expect_admin_settings_page(
      "/admin/config/developer",
      "/admin/features/developers/developer/settings",
      categories: "developer",
    )
  end

  # parity: rate-limits.access.admin-only
  it "redirects staff from the rate limit settings page but lists its settings to admins only" do
    expect_admin_settings_page(
      "/admin/config/rate-limits",
      "/admin/features/developers/rate-limits/settings",
      categories: "rate_limits",
    )
  end

  # parity: onebox.access.admin-only
  it "redirects staff from the onebox settings page but lists its settings to admins only" do
    expect_admin_settings_page(
      "/admin/config/onebox",
      "/admin/features/community/uploads-and-previews/onebox",
      categories: "onebox",
    )
  end

  # parity: files.access.admin-only
  it "redirects staff from the files settings page but lists its settings to admins only" do
    expect_admin_settings_page(
      "/admin/config/files",
      "/admin/features/community/uploads-and-previews/files",
      categories: "files",
    )
  end

  # parity: search-settings.access.admin-only
  it "redirects staff from the search settings page but lists its settings to admins only" do
    expect_admin_settings_page(
      "/admin/config/search",
      "/admin/features/site/search/settings",
      categories: "search",
    )
  end

  # parity: experimental.access.admin-only
  it "redirects staff from the experimental settings page but lists its settings to admins only" do
    expect_admin_settings_page(
      "/admin/config/experimental",
      "/admin/features/site/updates/experimental",
      filter_area: "experimental",
    )
  end
end
