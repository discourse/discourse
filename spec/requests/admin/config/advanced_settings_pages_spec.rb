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

  def expect_admin_settings_page(path, filter)
    expect_statuses(path, admin => 200, moderator => 200, user => 404)
    expect_statuses(
      "/admin/config/site_settings.json?#{filter.to_query}",
      admin => 200,
      moderator => 403,
    )
  end

  # parity: developer.access.admin-only
  it "serves the developer settings page to staff but lists its settings to admins only" do
    expect_admin_settings_page("/admin/config/developer", categories: "developer")
  end

  # parity: rate-limits.access.admin-only
  it "serves the rate limit settings page to staff but lists its settings to admins only" do
    expect_admin_settings_page("/admin/config/rate-limits", categories: "rate_limits")
  end

  # parity: onebox.access.admin-only
  it "serves the onebox settings page to staff but lists its settings to admins only" do
    expect_admin_settings_page("/admin/config/onebox", categories: "onebox")
  end

  # parity: files.access.admin-only
  it "serves the files settings page to staff but lists its settings to admins only" do
    expect_admin_settings_page("/admin/config/files", categories: "files")
  end

  # parity: search-settings.access.admin-only
  it "serves the search settings page to staff but lists its settings to admins only" do
    expect_admin_settings_page("/admin/config/search", categories: "search")
  end

  # parity: experimental.access.admin-only
  it "serves the experimental settings page to staff but lists its settings to admins only" do
    expect_admin_settings_page("/admin/config/experimental", filter_area: "experimental")
  end
end
