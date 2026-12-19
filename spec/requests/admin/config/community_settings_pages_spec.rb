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

  def expect_staff_redirect(path, target)
    [admin, moderator].each do |staff|
      sign_in(staff)
      get path
      expect(response).to redirect_permanently_to(target)
    end
    expect_statuses(path, user => 404)
  end

  def expect_admin_settings_page(path, target, filter)
    expect_staff_redirect(path, target)
    expect_statuses(
      "/admin/config/site_settings.json?#{filter.to_query}",
      admin => 200,
      moderator => 403,
    )
  end

  # parity: user-defaults.access.admin-only
  it "redirects staff from the user defaults settings page but lists its settings to admins only" do
    expect_admin_settings_page(
      "/admin/config/user-defaults",
      "/admin/features/site/user-defaults/settings",
      filter_area: "user_defaults",
    )
  end

  # parity: trust-levels.access.admin-only
  it "redirects staff from the trust levels settings page but lists its settings to admins only" do
    expect_admin_settings_page(
      "/admin/config/trust-levels",
      "/admin/features/moderation/trust-levels/settings",
      filter_area: "trust_levels",
    )
  end

  # parity: group-permissions.access.admin-only
  it "redirects staff from the group permissions settings page but lists its settings to admins only" do
    expect_admin_settings_page(
      "/admin/config/group-permissions",
      "/admin/features/members/groups/group-permissions",
      filter_area: "group_permissions",
    )
  end

  # parity: notifications.access.admin-only
  it "redirects staff from the notifications settings page but lists its settings to admins only" do
    expect_admin_settings_page(
      "/admin/config/notifications",
      "/admin/features/site/notifications/settings",
      filter_area: "notifications",
    )
  end

  # parity: localization.access.admin-only
  it "redirects staff from the localization settings page but lists its settings to admins only" do
    expect_admin_settings_page(
      "/admin/config/localization",
      "/admin/features/site/localization/languages",
      filter_area: "localization",
    )
  end

  # parity: analytics.access.admin-only
  it "redirects staff from the analytics settings page but lists its settings to admins only" do
    expect_admin_settings_page(
      "/admin/config/analytics-and-seo",
      "/admin/features/site/tracking-and-seo/analytics",
      filter_area: "analytics",
    )
  end

  # parity: site-admin.access.admin-only
  it "redirects staff from the site admin settings page but lists its settings to admins only" do
    expect_admin_settings_page(
      "/admin/config/site-admin",
      "/admin/features/site/about-your-site/site-admin",
      filter_area: "site_admin",
    )
  end

  # parity: legal.access.admin-only
  it "redirects staff from the legal settings page but lists its settings to admins only" do
    expect_admin_settings_page(
      "/admin/config/legal",
      "/admin/features/site/about-your-site/legal",
      filter_area: "legal",
    )
  end

  # parity: content.access.admin-only
  it "redirects staff from the content settings page but lists its settings to admins only" do
    expect_admin_settings_page(
      "/admin/config/content",
      "/admin/features/spaces/discussion/categories",
      filter_area: "categories_and_tags",
    )
  end

  # parity: security.access.admin-only
  it "redirects staff from the security settings page but lists its settings to admins only" do
    expect_admin_settings_page(
      "/admin/config/security",
      "/admin/features/site/security/settings",
      categories: "security",
    )
  end

  # parity: spam.access.admin-only
  it "redirects staff from the spam settings page but lists its settings to admins only" do
    expect_admin_settings_page(
      "/admin/config/spam",
      "/admin/features/moderation/spam/settings",
      categories: "spam",
    )
  end

  # parity: category-management.access.admin-only
  it "redirects staff from category management but lists its categories to admins only" do
    expect_staff_redirect(
      "/admin/config/category-management",
      "/admin/features/spaces/discussion/categories",
    )
    expect_statuses(
      "/admin/config/category-management/categories.json",
      admin => 200,
      moderator => 403,
    )
  end
end
