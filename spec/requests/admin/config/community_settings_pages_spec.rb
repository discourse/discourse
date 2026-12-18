# frozen_string_literal: true

RSpec.describe "Admin community and security settings pages" do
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

  # parity: user-defaults.access.admin-only
  it "serves the user defaults settings page to staff but lists its settings to admins only" do
    expect_admin_settings_page("/admin/config/user-defaults", filter_area: "user_defaults")
  end

  # parity: trust-levels.access.admin-only
  it "serves the trust levels settings page to staff but lists its settings to admins only" do
    expect_admin_settings_page("/admin/config/trust-levels", filter_area: "trust_levels")
  end

  # parity: group-permissions.access.admin-only
  it "serves the group permissions settings page to staff but lists its settings to admins only" do
    expect_admin_settings_page("/admin/config/group-permissions", filter_area: "group_permissions")
  end

  # parity: notifications.access.admin-only
  it "serves the notifications settings page to staff but lists its settings to admins only" do
    expect_admin_settings_page("/admin/config/notifications", filter_area: "notifications")
  end

  # parity: localization.access.admin-only
  it "serves the localization settings page to staff but lists its settings to admins only" do
    expect_admin_settings_page("/admin/config/localization", filter_area: "localization")
  end

  # parity: analytics.access.admin-only
  it "serves the analytics settings page to staff but lists its settings to admins only" do
    expect_admin_settings_page("/admin/config/analytics-and-seo", filter_area: "analytics")
  end

  # parity: site-admin.access.admin-only
  it "serves the site admin settings page to staff but lists its settings to admins only" do
    expect_admin_settings_page("/admin/config/site-admin", filter_area: "site_admin")
  end

  # parity: legal.access.admin-only
  it "serves the legal settings page to staff but lists its settings to admins only" do
    expect_admin_settings_page("/admin/config/legal", filter_area: "legal")
  end

  # parity: content.access.admin-only
  it "serves the content settings page to staff but lists its settings to admins only" do
    expect_admin_settings_page("/admin/config/content", filter_area: "categories_and_tags")
  end

  # parity: security.access.admin-only
  it "serves the security settings page to staff but lists its settings to admins only" do
    expect_admin_settings_page("/admin/config/security", categories: "security")
  end

  # parity: spam.access.admin-only
  it "serves the spam settings page to staff but lists its settings to admins only" do
    expect_admin_settings_page("/admin/config/spam", categories: "spam")
  end

  # parity: category-management.access.admin-only
  it "serves category management to staff but lists its categories to admins only" do
    expect_statuses(
      "/admin/config/category-management",
      admin => 200,
      moderator => 200,
      user => 404,
    )
    expect_statuses(
      "/admin/config/category-management/categories.json",
      admin => 200,
      moderator => 403,
    )
  end
end
