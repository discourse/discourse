# frozen_string_literal: true

# One URL per link in today's admin sidebar (ADMIN_NAV_MAP), grouped by who the server
# serves the app shell to. What a page then shows depends on its own JSON endpoints.
# Page loads of retired URLs by staff get a permanent redirect to the page's
# new home (AdminRedirects); that page's own access rules then apply.
RSpec.describe "Admin sidebar pages access" do
  fab!(:admin)
  fab!(:moderator)
  fab!(:user)

  let(:staff_pages) do
    %w[
      /admin
      /admin/users/settings
      /admin/users/list/active
      /admin/users/list/bots
      /admin/groups
      /admin/groups/settings
      /admin/whats-new
      /admin/reports
      /admin/reports/dashboard-settings
      /admin/config/content
      /admin/config/content/sharing
      /admin/config/content/posts-and-topics
      /admin/config/content/stats-and-thresholds
      /admin/config/category-management
      /admin/config/category-management/settings
      /admin/config/category-management/all
      /admin/config/login-and-authentication
      /admin/config/login-and-authentication/discourse-id
      /admin/config/login-and-authentication/authenticators
      /admin/config/login-and-authentication/discourseconnect
      /admin/config/notifications
      /admin/config/localization
      /admin/config/analytics-and-seo
      /admin/config/permalinks
      /admin/config/permalinks/settings
      /admin/config/user-defaults
      /admin/config/trust-levels
      /admin/config/group-permissions
      /admin/config/user-fields
      /admin/customize/watched_words
      /admin/config/site-admin
      /admin/config/legal
      /admin/config/flags
      /admin/config/flags/settings
      /admin/config/logo
      /admin/config/fonts
      /admin/config/colors
      /admin/config/interface
      /admin/config/emoji/settings
      /admin/config/navigation
      /admin/config/welcome-banner
      /admin/config/security
      /admin/config/spam
      /admin/logs/staff_action_logs
      /admin/logs/screened_emails
      /admin/logs/screened_ip_addresses
      /admin/logs/screened_urls
      /admin/logs/search_logs
      /admin/plugins
      /admin/config/developer
      /admin/config/mcp
      /admin/config/mcp/settings
      /admin/problem-checks
      /admin/config/rate-limits
      /admin/config/onebox
      /admin/config/files
      /admin/config/search
      /admin/config/experimental
    ]
  end

  let(:admin_only_pages) do
    %w[
      /admin/site_settings/category/all_results
      /admin/config/about
      /admin/badges
      /admin/badges/settings
      /admin/config/emoji
      /admin/config/customize/themes
      /admin/config/customize/components
      /admin/config/customize/theme-site-settings
      /admin/customize/site_texts
      /admin/email
      /admin/email/server-settings
      /admin/email/preview
      /admin/email/advanced-test
      /admin/email/templates
      /admin/customize/email_style
      /admin/customize/email_style/html
      /admin/email-logs
      /admin/email-logs/sent
      /admin/email-logs/skipped
      /admin/email-logs/bounced
      /admin/email-logs/received
      /admin/email-logs/rejected
      /logs
      /admin/backups
      /admin/backups/settings
      /admin/backups/logs
      /admin/api/keys
      /admin/api/keys/settings
      /admin/api/web_hooks
      /admin/customize/embedding
      /admin/customize/embedding/settings
    ]
  end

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

  # parity: access.pages.moderator
  it "serves moderators the staff pages and not the admin-only ones" do
    expect(statuses(moderator, staff_pages)).to eq(staff_pages.index_with(200))
    expect(statuses(moderator, admin_only_pages, follow: false).values.uniq - [301, 404]).to eq([])
  end

  # parity: access.pages.admin
  it "serves admins every page" do
    pages = staff_pages + admin_only_pages
    expect(statuses(admin, pages)).to eq(pages.index_with(200))
  end

  # parity: access.pages.non-staff
  it "hides every page from users and anonymous visitors" do
    pages = staff_pages + admin_only_pages
    expect(statuses(user, pages)).to eq(pages.index_with(404))
    expect(statuses(nil, pages)).to eq(pages.index_with(404))
  end

  it "serves the new navigation's pages to staff only" do
    expect(statuses(admin, feature_pages)).to eq(feature_pages.index_with(200))
    expect(statuses(moderator, feature_pages)).to eq(feature_pages.index_with(200))
    expect(statuses(user, feature_pages)).to eq(feature_pages.index_with(404))
    expect(statuses(nil, feature_pages)).to eq(feature_pages.index_with(404))
  end
end
