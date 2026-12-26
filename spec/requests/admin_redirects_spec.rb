# frozen_string_literal: true

RSpec.describe "Old admin URLs" do
  fab!(:admin)
  fab!(:moderator)
  fab!(:user)

  after { AdminRedirects.reset! }

  def expect_redirect_to(path)
    expect(response.status).to eq(301)
    expect(response.location).to eq(path)
  end

  def stub_plugin_redirects(*redirects)
    plugin = Plugin::Instance.new(Plugin::Metadata.parse("# name: old-thing"))
    allow(plugin).to receive(:admin_features).and_return(redirects:)
    allow(Discourse).to receive(:plugins_sorted_by_name).and_return([plugin])
    AdminRedirects.reset!
  end

  context "when the new admin navigation is on" do
    before { SiteSetting.admin_new_navigation = true }

    context "as staff" do
      before { sign_in(admin) }

      it "redirects a page load permanently to the tab that lists its settings, with the query string" do
        get "/admin/config/logo?filter=favicon"

        expect(response.status).to eq(301)
        expect(response.location).to end_with(
          "/admin/features/appearance/branding/logo?filter=favicon",
        )
        expect(response.headers["Cache-Control"]).to eq("no-cache")
      end

      it "sends Developer's settings page and its old tabs to Debug" do
        get "/admin/config/developer"
        expect(response.location).to end_with("/admin/features/developers/debug/debug")

        get "/admin/features/developers/developer/safe-mode"
        expect(response.location).to end_with("/admin/features/developers/debug/debug")
      end

      it "sends today's About page and About your site's old General tab to Community" do
        %w[/admin/config/about /admin/features/site/about-your-site/general].each do |path|
          get path
          expect(response.status).to eq(301), path
          expect(response.location).to end_with("/admin/features/site/about-your-site/community")
        end
      end

      it "sends today's reports settings page and Reports' old Settings tab to its Advanced tab" do
        %w[
          /admin/reports/dashboard-settings
          /admin/features/analytics/reports/settings
        ].each do |path|
          get path
          expect(response.status).to eq(301), path
          expect(response.location).to end_with("/admin/features/analytics/reports/advanced")
        end
      end

      it "fills the target from the old path's segments" do
        stub_plugin_redirects(
          { from: "/admin/plugins/old-thing/:tab", to: "/admin/features/appearance/branding/:tab" },
        )

        get "/admin/plugins/old-thing/fonts"

        expect_redirect_to("/admin/features/appearance/branding/fonts")
      end

      it "redirects the site settings pages to All settings" do
        get "/admin/site_settings/category/required?filter=title"
        expect_redirect_to("/admin/all-settings?filter=title")

        get "/admin/site_settings/category/plugins"
        expect_redirect_to("/admin/all-settings?filter=category%3Aplugins")

        get "/admin/search"
        expect(response.status).to eq(200)
      end

      it "redirects moderators to the tabs they have, and leaves them on today's pages otherwise" do
        sign_in(moderator)

        {
          "/admin/users/list/staff" => "/admin/features/members/users/all-users?list=staff",
          "/admin/reports/signups" => "/admin/features/analytics/reports/reports/signups",
          "/admin/logs/screened_urls" =>
            "/admin/features/moderation/logs-and-screening/screened-urls",
          "/admin/customize/watched_words/action/block" =>
            "/admin/features/moderation/watched-words/block",
          "/admin/dashboard" => "/admin/features/analytics/dashboard/highlights",
        }.each do |path, target|
          get path
          expect_redirect_to(target)
        end

        get "/admin/config/logo"
        expect(response.status).to eq(200)

        get "/admin/api/keys/settings"
        expect(response.status).to eq(404)

        get "/admin/site_settings"
        expect(response).not_to be_redirect
      end

      it "redirects a category type's list to the Categories tab filtered to it" do
        get "/admin/config/category-management/support"

        expect_redirect_to("/admin/features/spaces/discussion/categories?type=support")
      end

      it "redirects the category settings pages to the Category settings tab" do
        %w[/admin/config/content /admin/config/category-management/settings].each do |path|
          get path
          expect_redirect_to("/admin/features/spaces/discussion/category-settings")
        end
      end

      it "redirects today's lists to the tabs that show them in place" do
        {
          "/admin/reports" => "/admin/features/analytics/reports/reports",
          "/admin/dashboard" => "/admin/features/analytics/dashboard/highlights",
          "/admin/dashboard?end_date=2026-03-31&range=custom&start_date=2026-03-01" =>
            "/admin/features/analytics/dashboard/highlights?end_date=2026-03-31&range=custom&start_date=2026-03-01",
          "/admin/plugins" => "/admin/features/advanced/plugins/settings",
          "/admin/backups" => "/admin/features/advanced/backups/backups",
          "/admin/backups/logs" => "/admin/features/advanced/backups/logs",
          "/admin/customize/form-templates" => "/admin/features/community/composer/form-templates",
          "/admin/config/user-fields" => "/admin/features/members/user-fields/user-fields",
          "/admin/config/permalinks" => "/admin/features/site/tracking-and-seo/permalinks",
          "/admin/config/flags" => "/admin/features/moderation/moderation/flags",
          "/admin/badges" => "/admin/features/members/badges/badges",
          "/admin/api/keys" => "/admin/features/developers/api-keys/api-keys",
          "/admin/api/web_hooks" => "/admin/features/developers/webhooks/settings",
          "/admin/customize/embedding" => "/admin/features/developers/embed-on-your-site/hosts",
          "/admin/customize/embedding/posts_and_topics" =>
            "/admin/features/developers/embed-on-your-site/posts-and-topics",
          "/admin/customize/embedding/crawlers" =>
            "/admin/features/developers/embed-on-your-site/crawlers",
          "/admin/config/emoji" => "/admin/features/community/emoji-and-reactions/emoji",
          "/admin/email/templates" => "/admin/features/site/email-settings/templates",
          "/admin/config/mcp" => "/admin/features/developers/mcp-server/overview",
          "/admin/config/mcp/access" => "/admin/features/developers/mcp-server/access",
          "/admin/config/mcp/clients" => "/admin/features/developers/mcp-server/oauth-clients",
          "/admin/config/mcp/capabilities" => "/admin/features/developers/mcp-server/capabilities",
          "/admin/config/mcp/authorizations" =>
            "/admin/features/developers/mcp-server/authorizations",
          "/admin/config/mcp/activity" => "/admin/features/developers/mcp-server/activity",
          "/admin/logs/screened_urls" =>
            "/admin/features/moderation/logs-and-screening/screened-urls",
          "/admin/logs/screened_emails" =>
            "/admin/features/moderation/logs-and-screening/screened-emails",
          "/admin/logs/screened_ip_addresses" =>
            "/admin/features/moderation/logs-and-screening/screened-ips",
          "/admin/email-logs" => "/admin/features/advanced/email-logs/sent",
          "/admin/email-logs/skipped" => "/admin/features/advanced/email-logs/skipped",
          "/admin/email-logs/bounced" => "/admin/features/advanced/email-logs/bounced",
          "/admin/email-logs/received" => "/admin/features/advanced/email-logs/received",
          "/admin/email-logs/rejected" => "/admin/features/advanced/email-logs/rejected",
          "/admin/email/advanced-test" => "/admin/features/site/email-settings/advanced-test",
          "/admin/email/server-settings" => "/admin/features/site/email-settings/server",
          "/admin/email/preview?email_type=password_reset&username=sam" =>
            "/admin/features/site/email-settings/preview?email_type=password_reset&username=sam",
          "/admin/email/preview-digest?last_seen_at=2026-12-01&theme_id=43" =>
            "/admin/features/site/email-settings/preview?last_seen_at=2026-12-01&theme_id=43",
          "/admin/customize/email_style" => "/admin/features/site/email-settings/appearance",
          "/admin/customize/email_style/html" => "/admin/features/site/email-settings/appearance",
          "/admin/customize/email_style/css" =>
            "/admin/features/site/email-settings/appearance?field=css",
          "/admin/customize/site_texts?q=Test&locale=en" =>
            "/admin/features/site/localization/site-texts?q=Test&locale=en",
          "/admin/config/colors" => "/admin/features/appearance/branding/color-palettes",
          "/admin/config/customize/components?filter=air" =>
            "/admin/features/appearance/themes-and-components/components?filter=air",
          "/admin/customize/components" =>
            "/admin/features/appearance/themes-and-components/components",
          "/admin/config/customize/themes" =>
            "/admin/features/appearance/themes-and-components/themes",
          "/admin/customize/themes" => "/admin/features/appearance/themes-and-components/themes",
          "/admin/config/customize/themes?repoName=y&repoUrl=x" =>
            "/admin/features/appearance/themes-and-components/themes?repoName=y&repoUrl=x",
          "/admin/config/customize/theme-site-settings" =>
            "/admin/features/appearance/themes-and-components/theme-site-settings",
          "/admin/config/welcome-banner" =>
            "/admin/features/appearance/interface-and-layout/welcome-banner",
          "/admin/customize/robots" => "/admin/features/site/tracking-and-seo/robots-txt",
          "/admin/whats-new?scrollTo=enable_new_editor" =>
            "/admin/features/site/updates/what-s-new?scrollTo=enable_new_editor",
          "/admin/config/upcoming-changes?changeNamesFilter=enable_new_editor" =>
            "/admin/features/site/updates/upcoming-changes?changeNamesFilter=enable_new_editor",
          "/admin/logs/search_logs?period=weekly&searchType=header" =>
            "/admin/features/moderation/logs-and-screening/search-logs?period=weekly&searchType=header",
          "/admin/problem-checks" => "/admin/features/advanced/problem-checks/checks",
          "/admin/config/login-and-authentication/discourse-id" =>
            "/admin/features/login-and-authentication/discourse-id/settings",
          "/admin/groups?filter=disc&type=automatic" =>
            "/admin/features/members/groups/all-groups?filter=disc&type=automatic",
          "/admin/customize/watched_words" => "/admin/features/moderation/watched-words/block",
          "/admin/logs" => "/admin/features/moderation/logs-and-screening/staff-actions",
          "/admin/logs/staff_action_logs?filters=%7B%22acting_user%22%3A%22sam%22%7D" =>
            "/admin/features/moderation/logs-and-screening/staff-actions?filters=%7B%22acting_user%22%3A%22sam%22%7D",
          "/admin/customize/watched_words/action/require_approval" =>
            "/admin/features/moderation/watched-words/require-approval",
          "/admin/customize/watched_words/action/censor?filter=darn" =>
            "/admin/features/moderation/watched-words/censor?filter=darn",
          "/admin/customize/colors" => "/admin/features/appearance/branding/color-palettes",
          "/admin/users" => "/admin/features/members/users/all-users",
          "/admin/users/list/active" => "/admin/features/members/users/all-users",
          "/admin/users/list/bots?username=sam" =>
            "/admin/features/members/users/all-users?list=bots&username=sam",
          "/admin/users/list/staff" => "/admin/features/members/users/all-users?list=staff",
        }.each do |path, target|
          get path
          expect(response.status).to eq(301), path
          expect(response.location).to eq(target)
        end
      end

      it "redirects today's detail pages to their pages under the tabs" do
        {
          "/admin/badges/5" => "/admin/features/members/badges/badges/5",
          "/admin/badges/award/5" => "/admin/features/members/badges/badges/5/award",
          "/admin/api/keys/new" => "/admin/features/developers/api-keys/api-keys/new",
          "/admin/api/keys/3" => "/admin/features/developers/api-keys/api-keys/3",
          "/admin/api/web_hooks/3/edit" => "/admin/features/developers/webhooks/settings/3/edit",
          "/admin/customize/embedding/new" =>
            "/admin/features/developers/embed-on-your-site/hosts/new",
          "/admin/customize/embedding/5" => "/admin/features/developers/embed-on-your-site/hosts/5",
          "/admin/config/flags/3" => "/admin/features/moderation/moderation/flags/3",
          "/admin/config/permalinks/new" => "/admin/features/site/tracking-and-seo/permalinks/new",
          "/admin/config/user-fields/4/edit" =>
            "/admin/features/members/user-fields/user-fields/4/edit",
          "/admin/customize/form-templates/3/translations" =>
            "/admin/features/community/composer/form-templates/3/translations",
          "/admin/config/emoji/import" =>
            "/admin/features/community/emoji-and-reactions/emoji/import",
          "/admin/email/templates/user_notifications.signup" =>
            "/admin/features/site/email-settings/templates/user_notifications.signup",
          "/admin/customize/site_texts/js.topic.title?locale=en" =>
            "/admin/features/site/localization/site-texts/js.topic.title?locale=en",
          "/admin/config/colors/1" => "/admin/features/appearance/branding/color-palettes/1",
          "/admin/customize/colors/1" => "/admin/features/appearance/branding/color-palettes/1",
          "/admin/users/bots/new" => "/admin/features/members/users/all-users/bots/new",
          "/admin/users/5/sam" => "/admin/features/members/users/all-users/5/sam",
          "/admin/users/5/sam/tl3_requirements" =>
            "/admin/features/members/users/all-users/5/sam/tl3_requirements",
          "/admin/users/5/sam/badges" => "/admin/features/members/users/all-users/5/sam/badges",
          "/admin/config/mcp/access/new" => "/admin/features/developers/mcp-server/access/new",
          "/admin/config/mcp/access/7/edit" =>
            "/admin/features/developers/mcp-server/access/7/edit",
          "/admin/config/mcp/clients/new" =>
            "/admin/features/developers/mcp-server/oauth-clients/new",
          "/admin/config/mcp/clients/8" => "/admin/features/developers/mcp-server/oauth-clients/8",
          "/admin/config/mcp/clients/8/edit" =>
            "/admin/features/developers/mcp-server/oauth-clients/8/edit",
          "/admin/reports/signups?start_date=2026-01-01" =>
            "/admin/features/analytics/reports/reports/signups?start_date=2026-01-01",
        }.each do |path, target|
          get path
          expect(response.status).to eq(301), path
          expect(response.location).to eq(target)
        end
      end

      it "lets a plugin's entry for one report beat the reports pattern" do
        stub_plugin_redirects(
          {
            from: "/admin/reports/sentiment_analysis",
            to: "/admin/features/analytics/sentiment-analysis/report",
          },
        )

        get "/admin/reports/sentiment_analysis"
        expect(response.status).not_to eq(301)

        get "/admin/reports/signups"
        expect_redirect_to("/admin/features/analytics/reports/reports/signups")
      end

      it "keeps the form templates pages while their tab is hidden" do
        SiteSetting.enable_form_templates = false

        get "/admin/customize/form-templates"
        expect(response.status).to eq(200)

        get "/admin/customize/form-templates/new"
        expect(response.status).to eq(200)
      end

      it "keeps today's page when the target opens it or is not served yet" do
        [
          # All settings isn't the admin search page's replacement yet.
          "/admin/search",
        ].each do |path|
          expect(AdminRedirects.target_for(path)).to be_present
          get path
          expect(response.status).to eq(200), path
        end
      end

      it "only redirects to a feature tab the registry lists its settings on" do
        stub_plugin_redirects(
          { from: "/admin/plugins/old-thing", to: "/admin/features/appearance/branding/nothing" },
          { from: "/admin/plugins/old-other", to: "/admin/features/appearance/branding/logo" },
        )

        get "/admin/plugins/old-thing"
        expect(response.status).not_to eq(301)

        get "/admin/plugins/old-other"
        expect_redirect_to("/admin/features/appearance/branding/logo")
      end

      it "leaves JSON and XHR requests alone" do
        get "/admin/config/logo.json"
        expect(response.status).not_to eq(301)

        get "/admin/config/logo", headers: { "X-Requested-With" => "XMLHttpRequest" }
        expect(response.status).not_to eq(301)
      end
    end

    it "shows anyone else what they saw before" do
      sign_in(user)
      get "/admin/config/logo"
      expect(response.status).to eq(404)

      sign_out
      get "/admin/config/logo"
      expect(response.status).to eq(404)
    end
  end

  context "when the new admin navigation is off" do
    before { SiteSetting.admin_new_navigation = false }

    it "serves today's pages" do
      sign_in(admin)

      get "/admin/config/logo"
      expect(response.status).to eq(200)

      get "/admin/config/about"
      expect(response.status).to eq(200)

      get "/admin/reports/dashboard-settings"
      expect(response.status).to eq(200)

      get "/admin/config/category-management/support"
      expect(response.status).to eq(200)

      %w[
        /admin/config/category-management/settings
        /admin/config/content
        /admin/reports
        /admin/badges
        /admin/badges/5
        /admin/api/keys
        /admin/api/keys/new
        /admin/customize/embedding
        /admin/customize/embedding/new
        /admin/config/mcp
        /admin/config/mcp/access/new
        /admin/config/mcp/clients/8
        /admin/config/mcp/activity
        /admin/reports/signups
        /admin/logs/screened_urls
        /admin/logs/screened_emails
        /admin/logs/screened_ip_addresses
        /admin/email-logs
        /admin/email-logs/bounced
        /admin/email/advanced-test
        /admin/email/server-settings
        /admin/email/preview
        /admin/customize/email_style
        /admin/customize/email_style/css
        /admin/config/customize/components
        /admin/config/customize/themes
        /admin/config/customize/theme-site-settings
        /admin/customize/robots
        /admin/whats-new
        /admin/problem-checks
        /admin/config/login-and-authentication/discourse-id
        /admin/groups
        /admin/customize/watched_words/action/block
        /admin/logs/staff_action_logs
        /admin/config/upcoming-changes
        /admin/logs/search_logs
      ].each do |path|
        get path
        expect(response.status).to eq(200), path
      end

      get "/admin/site_settings/category/required"
      expect(response.status).to eq(200)
    end

    it "shows anyone else what they saw before" do
      sign_in(user)
      get "/admin/config/logo"
      expect(response.status).to eq(404)
    end
  end
end
