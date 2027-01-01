import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import { adminPageRedirectTarget } from "discourse/admin/lib/admin-page-redirects";
import {
  adminRedirectEntries,
  adminRedirectEntry,
  adminRedirectTarget,
  resetAdminRedirects,
} from "discourse/admin/lib/admin-redirects";
import PreloadStore from "discourse/lib/preload-store";
import { addAdminFeature } from "discourse/tests/helpers/admin-ia-helpers";
import { logIn } from "discourse/tests/helpers/qunit-helpers";

// The map's old detail URLs, with sample values for their segments → today's
// route for the URL, the route of its page under the feature tab, or null
// while that page isn't served under the tab, and whether the old URL
// redirects there (by default, while the page is served).
const OLD_DETAIL_URLS = {
  "/admin/users/bots/new": ["adminBotsNew", "adminBotNew"],
  "/admin/users/2/sam": ["adminUser.index", "adminUserPage"],
  "/admin/users/2/sam/badges": ["adminUser.badges", "adminUserBadges"],
  "/admin/users/2/sam/tl3_requirements": [
    "adminUser.tl3Requirements",
    "adminUserTl3Requirements",
  ],
  "/admin/api/keys/new": ["adminApiKeys.new", "adminApiKeyNew"],
  "/admin/api/keys/12": ["adminApiKeys.show", "adminApiKey"],
  "/admin/api/web_hooks/new": ["adminWebHooks.new", "adminWebHookNew"],
  "/admin/api/web_hooks/3": ["adminWebHooks.show", "adminWebHook"],
  "/admin/api/web_hooks/3/edit": ["adminWebHooks.edit", "adminWebHookEdit"],
  "/admin/customize/embedding/new": [
    "adminEmbedding.new",
    "adminEmbeddingHostNew",
  ],
  "/admin/customize/embedding/5": ["adminEmbedding.edit", "adminEmbeddingHost"],
  "/admin/badges/award/7": ["adminBadges.award", "adminBadgeAward"],
  "/admin/badges/7": ["adminBadges.show", "adminBadge"],
  "/admin/badges/new": ["adminBadges.show", "adminBadge"],
  "/admin/config/colors/4": [
    "adminConfig.colorPalettes.show",
    "adminColorPalette",
  ],
  "/admin/customize/colors/4": [
    "adminCustomize.colors-show",
    "adminColorPalette",
  ],
  "/admin/config/emoji/new": ["adminEmojis.new", "adminEmojiNew"],
  "/admin/config/emoji/import": ["adminEmojis.import", "adminEmojiImport"],
  "/admin/config/flags/new": ["adminConfig.flags.new", "adminFlagNew"],
  "/admin/config/flags/5": ["adminConfig.flags.edit", "adminFlag"],
  "/admin/config/mcp/access/new": [
    "adminConfig.mcp.access.new",
    "adminMcpAccessNew",
  ],
  "/admin/config/mcp/access/41/edit": [
    "adminConfig.mcp.access.edit",
    "adminMcpAccessEdit",
  ],
  "/admin/config/mcp/clients/new": [
    "adminConfig.mcp.clients.new",
    "adminMcpClientNew",
  ],
  "/admin/config/mcp/clients/8": [
    "adminConfig.mcp.clients.show",
    "adminMcpClient",
  ],
  "/admin/config/mcp/clients/8/edit": [
    "adminConfig.mcp.clients.edit",
    "adminMcpClientEdit",
  ],
  "/admin/config/permalinks/new": ["adminPermalinks.new", "adminPermalinkNew"],
  "/admin/config/permalinks/6": ["adminPermalinks.edit", "adminPermalink"],
  "/admin/config/user-fields/new": ["adminUserFields.new", "adminUserFieldNew"],
  "/admin/config/user-fields/9/edit": [
    "adminUserFields.edit",
    "adminUserFieldEdit",
  ],
  "/admin/customize/form-templates/new": [
    "adminCustomizeFormTemplates.new",
    "adminFormTemplateNew",
  ],
  "/admin/customize/form-templates/3": [
    "adminCustomizeFormTemplates.edit",
    "adminFormTemplateEdit",
  ],
  "/admin/customize/form-templates/3/translations": [
    "adminCustomizeFormTemplates.translations",
    "adminFormTemplateTranslations",
  ],
  // Site text keys have dots; `/admin/customize/:type/:theme_id` must not
  // take them (spike a242f08a293).
  "/admin/customize/site_texts/js.topic.title": [
    "adminSiteText.edit",
    "adminSiteTextEdit",
  ],
  "/admin/email/templates/user_notifications.mailing_list": [
    "adminEmailTemplates.edit",
    "adminEmailTemplateEdit",
  ],
  "/admin/reports/signups": ["adminReports.show", "adminReport"],
};

const UNDER_A_TAB = /^\/admin\/features\/[^/]+\/[^/]+\/[^/]+\/.+$/;

module("Unit | Lib | admin-page-redirects", function (hooks) {
  setupTest(hooks);

  hooks.afterEach(function () {
    PreloadStore.remove("adminFeatures");
    resetAdminRedirects();
  });

  const admin = { admin: true, staff: true };

  test("follows the map to a feature tab that lists its settings in place", function (assert) {
    assert.strictEqual(
      adminPageRedirectTarget("/admin/config/logo?x=1", admin),
      "/admin/features/appearance/branding/logo?x=1"
    );
    assert.strictEqual(
      adminPageRedirectTarget("/admin/config/interface/", admin),
      "/admin/features/appearance/interface-and-layout/settings"
    );
  });

  test("follows the map to a tab with the query the tab reads", function (assert) {
    assert.strictEqual(
      adminPageRedirectTarget(
        "/admin/config/category-management/support",
        admin
      ),
      "/admin/features/spaces/discussion/categories?type=support"
    );
    assert.strictEqual(
      adminPageRedirectTarget(
        "/admin/config/category-management/settings",
        admin
      ),
      "/admin/features/spaces/discussion/category-settings",
      "the settings page, not a type"
    );
    assert.strictEqual(
      adminPageRedirectTarget("/admin/users/list/bots?username=sam", admin),
      "/admin/features/members/users/all-users?list=bots&username=sam"
    );

    PreloadStore.store("adminFeatures", {
      redirects: [
        {
          from: "/admin/plugins/old-sorted",
          to: "/admin/features/spaces/discussion/categories?sort=x",
        },
        {
          from: "/admin/plugins/old-typed",
          to: "/admin/features/appearance/branding/logo?type=x",
        },
      ],
    });
    resetAdminRedirects();

    assert.strictEqual(
      adminPageRedirectTarget("/admin/plugins/old-sorted", admin),
      null,
      "a query the tab doesn't read"
    );
    assert.strictEqual(
      adminPageRedirectTarget("/admin/plugins/old-typed", admin),
      null,
      "another tab's query"
    );
  });

  test("follows the map to a feature tab that shows a page in place", function (assert) {
    logIn(this.owner).setProperties({ can_see_emails: true, can_see_ip: true });
    const lists = {
      "/admin/reports": "/admin/features/analytics/reports/reports",
      "/admin/dashboard": "/admin/features/analytics/dashboard/highlights",
      "/admin/dashboard?range=custom&start_date=2026-03-01&end_date=2026-03-31":
        "/admin/features/analytics/dashboard/highlights?range=custom&start_date=2026-03-01&end_date=2026-03-31",
      "/admin/plugins": "/admin/features/advanced/plugins/settings",
      "/admin/backups": "/admin/features/advanced/backups/backups",
      "/admin/backups/logs": "/admin/features/advanced/backups/logs",
      "/admin/customize/form-templates":
        "/admin/features/community/composer/form-templates",
      "/admin/config/user-fields":
        "/admin/features/members/user-fields/user-fields",
      "/admin/config/permalinks":
        "/admin/features/site/tracking-and-seo/permalinks",
      "/admin/config/flags": "/admin/features/moderation/moderation/flags",
      "/admin/badges": "/admin/features/members/badges/badges",
      "/admin/api/keys": "/admin/features/developers/api-keys/api-keys",
      "/admin/api/web_hooks": "/admin/features/developers/webhooks/settings",
      "/admin/customize/embedding":
        "/admin/features/developers/embed-on-your-site/hosts",
      "/admin/customize/embedding/posts_and_topics":
        "/admin/features/developers/embed-on-your-site/posts-and-topics",
      "/admin/customize/embedding/crawlers":
        "/admin/features/developers/embed-on-your-site/crawlers",
      "/admin/config/emoji":
        "/admin/features/community/emoji-and-reactions/emoji",
      "/admin/email/templates": "/admin/features/site/email-settings/templates",
      "/admin/config/mcp": "/admin/features/developers/mcp-server/overview",
      "/admin/config/mcp/access":
        "/admin/features/developers/mcp-server/access",
      "/admin/config/mcp/clients":
        "/admin/features/developers/mcp-server/oauth-clients",
      "/admin/config/mcp/capabilities":
        "/admin/features/developers/mcp-server/capabilities",
      "/admin/config/mcp/authorizations":
        "/admin/features/developers/mcp-server/authorizations",
      "/admin/config/mcp/activity":
        "/admin/features/developers/mcp-server/activity",
      "/admin/logs/screened_urls":
        "/admin/features/moderation/logs-and-screening/screened-urls",
      "/admin/logs/screened_emails":
        "/admin/features/moderation/logs-and-screening/screened-emails",
      "/admin/logs/screened_ip_addresses":
        "/admin/features/moderation/logs-and-screening/screened-ips",
      "/admin/email-logs": "/admin/features/advanced/email-logs/sent",
      "/admin/email-logs/skipped":
        "/admin/features/advanced/email-logs/skipped",
      "/admin/email-logs/bounced":
        "/admin/features/advanced/email-logs/bounced",
      "/admin/email-logs/received":
        "/admin/features/advanced/email-logs/received",
      "/admin/email-logs/rejected":
        "/admin/features/advanced/email-logs/rejected",
      "/admin/email/advanced-test":
        "/admin/features/site/email-settings/advanced-test",
      "/admin/email/server-settings":
        "/admin/features/site/email-settings/server",
      "/admin/email/preview": "/admin/features/site/email-settings/preview",
      "/admin/customize/email_style":
        "/admin/features/site/email-settings/appearance",
      "/admin/customize/email_style/html":
        "/admin/features/site/email-settings/appearance",
      "/admin/customize/email_style/css":
        "/admin/features/site/email-settings/appearance?field=css",
      "/admin/email/preview-digest":
        "/admin/features/site/email-settings/preview",
      "/admin/config/colors":
        "/admin/features/appearance/branding/color-palettes",
      "/admin/config/customize/themes":
        "/admin/features/appearance/themes-and-components/themes",
      "/admin/customize/themes":
        "/admin/features/appearance/themes-and-components/themes",
      "/admin/config/customize/themes?repoUrl=x&repoName=y":
        "/admin/features/appearance/themes-and-components/themes?repoUrl=x&repoName=y",
      "/admin/config/customize/components":
        "/admin/features/appearance/themes-and-components/components",
      "/admin/customize/components":
        "/admin/features/appearance/themes-and-components/components",
      "/admin/config/customize/theme-site-settings":
        "/admin/features/appearance/themes-and-components/theme-site-settings",
      "/admin/customize/robots":
        "/admin/features/site/tracking-and-seo/robots-txt",
      "/admin/whats-new?scrollTo=enable_new_editor":
        "/admin/features/site/updates/what-s-new?scrollTo=enable_new_editor",
      "/admin/problem-checks": "/admin/features/advanced/problem-checks/checks",
      "/admin/config/login-and-authentication/discourse-id":
        "/admin/features/login-and-authentication/discourse-id/settings",
      "/admin/groups?filter=disc&type=automatic":
        "/admin/features/members/groups/all-groups?filter=disc&type=automatic",
      "/admin/logs":
        "/admin/features/moderation/logs-and-screening/staff-actions",
      "/admin/logs/staff_action_logs":
        "/admin/features/moderation/logs-and-screening/staff-actions",
      "/admin/customize/watched_words":
        "/admin/features/moderation/watched-words/block",
      "/admin/customize/watched_words/action/require_approval":
        "/admin/features/moderation/watched-words/require-approval",
      "/admin/customize/watched_words/action/censor?filter=darn":
        "/admin/features/moderation/watched-words/censor?filter=darn",
      "/admin/logs/search_logs?period=weekly&searchType=header":
        "/admin/features/moderation/logs-and-screening/search-logs?period=weekly&searchType=header",
      "/admin/config/upcoming-changes?changeNamesFilter=enable_new_editor":
        "/admin/features/site/updates/upcoming-changes?changeNamesFilter=enable_new_editor",
    };

    Object.entries(lists).forEach(([url, target]) =>
      assert.strictEqual(adminPageRedirectTarget(url, admin), target, url)
    );
  });

  test("follows the map to a detail page the router serves under the tab", function (assert) {
    const routes = {
      "/admin/features/members/badges/badges/5": "adminBadge",
      "/admin/features/developers/api-keys/api-keys/new": "adminApiKeyNew",
      "/admin/features/appearance/branding/color-palettes/1":
        "adminColorPalette",
      "/admin/features/site/email-settings/templates/x": "unknown",
    };
    const router = { recognize: (url) => ({ name: routes[url] }) };

    assert.strictEqual(
      adminPageRedirectTarget("/admin/badges/5", admin, router),
      "/admin/features/members/badges/badges/5"
    );
    assert.strictEqual(
      adminPageRedirectTarget("/admin/api/keys/new", admin, router),
      "/admin/features/developers/api-keys/api-keys/new"
    );
    assert.strictEqual(
      adminPageRedirectTarget("/admin/config/colors/1", admin, router),
      "/admin/features/appearance/branding/color-palettes/1"
    );
    assert.strictEqual(
      adminPageRedirectTarget("/admin/email/templates/x", admin, router),
      null,
      "a detail page the router doesn't serve under the tab"
    );
    assert.strictEqual(
      adminPageRedirectTarget("/admin/badges/5", admin),
      null,
      "without a router"
    );
  });

  test("every old detail URL is recognized as today's page, and its target as the page under the tab", function (assert) {
    this.owner.setupRouter();
    const router = this.owner.lookup("service:router");
    this.owner.lookup("service:site-settings").enable_form_templates = true;

    const detailEntries = adminRedirectEntries().filter(({ to }) =>
      UNDER_A_TAB.test(to.split("?")[0])
    );
    const covered = Object.keys(OLD_DETAIL_URLS).map(
      (url) => adminRedirectEntry(url)?.from
    );
    assert.deepEqual(
      detailEntries.map(({ from }) => from).filter((f) => !covered.includes(f)),
      [],
      "every detail entry of the map has a sample URL here"
    );

    for (const [
      url,
      [todaysRoute, pageRoute, redirects = Boolean(pageRoute)],
    ] of Object.entries(OLD_DETAIL_URLS)) {
      const target = adminRedirectTarget(url);
      assert.true(UNDER_A_TAB.test(target), `${url} → ${target}`);
      assert.strictEqual(
        router.recognize(url)?.name,
        todaysRoute,
        `${url} opens today's page`
      );

      // A page not served yet falls through to the app's not-found route,
      // and the old URL stays on today's page.
      const targetRoute = pageRoute ?? "unknown";
      const redirect = redirects ? target : null;
      assert.strictEqual(
        router.recognize(target)?.name,
        targetRoute,
        `${target} is its page under the tab`
      );
      assert.strictEqual(
        adminPageRedirectTarget(url, admin, router),
        redirect,
        `${url} redirects while its page is served`
      );
    }
  });

  test("leaves the form templates page while its tab is hidden", function (assert) {
    this.owner.lookup("service:site-settings").enable_form_templates = false;

    assert.strictEqual(
      adminPageRedirectTarget("/admin/customize/form-templates", admin),
      null
    );
  });

  test("follows the site settings pages to All settings", function (assert) {
    assert.strictEqual(
      adminPageRedirectTarget("/admin/site_settings?dependsOn=x", admin),
      "/admin/all-settings?filter=depends_on%3Ax"
    );
    assert.strictEqual(
      adminPageRedirectTarget("/admin/site_settings/category/required", admin),
      "/admin/all-settings?filter=category%3Arequired"
    );
    assert.strictEqual(
      adminPageRedirectTarget("/admin/search?filter=x", admin),
      null,
      "the admin search page stays"
    );
  });

  test("follows a link to one setting of an old settings page to All settings", function (assert) {
    const targets = {
      "/admin/config/spam?filter=x&a=1": "/admin/all-settings?filter=x",
      "/admin/config/spam": "/admin/features/moderation/spam/settings",
      "/admin/plugins/sorted/settings?filter=x": "/admin/all-settings?filter=x",
      "/admin/plugins/sorted/settings": null,
      "/admin/plugins/without-feature/settings?filter=x": null,
    };
    addAdminFeature({
      section: "community",
      item: { id: "sorted", name: "Sorted", plugin: "sorted" },
      tabs: [{ id: "settings", name: "Settings" }],
    });

    Object.entries(targets).forEach(([url, target]) =>
      assert.strictEqual(adminPageRedirectTarget(url, admin), target, url)
    );
    assert.strictEqual(
      adminPageRedirectTarget("/admin/plugins/sorted/settings?filter=x", {
        moderator: true,
      }),
      null,
      "only admins have All settings"
    );
  });

  test("leaves other old URLs to today's routes", function (assert) {
    // A detail page under a tab.
    assert.strictEqual(
      adminPageRedirectTarget("/admin/users/1/sam", admin),
      null
    );
    // Not in the map.
    assert.strictEqual(
      adminPageRedirectTarget("/admin/customize/site_texts/js.foo", admin),
      null
    );
  });

  test("a plugin's entry for one report beats the reports pattern", function (assert) {
    this.owner.setupRouter();
    const router = this.owner.lookup("service:router");
    PreloadStore.store("adminFeatures", {
      redirects: [
        {
          from: "/admin/reports/sentiment_analysis",
          to: "/admin/features/analytics/sentiment-analysis/report",
        },
      ],
    });
    resetAdminRedirects();

    assert.strictEqual(
      adminPageRedirectTarget(
        "/admin/reports/sentiment_analysis",
        admin,
        router
      ),
      null
    );
    assert.strictEqual(
      adminPageRedirectTarget("/admin/reports/signups", admin, router),
      "/admin/features/analytics/reports/reports/signups"
    );
  });

  test("follows a plugin's settings page to its tab opening the page that edits them", function (assert) {
    // As plugins/automation/config/admin_features.yml declares it.
    addAdminFeature({
      section: "community",
      item: { id: "automation", name: "Automation", plugin: "automation" },
      tabs: [
        {
          id: "automations",
          name: "Automations",
          route: "adminPlugins.show.automation",
          routeModels: ["automation"],
          settingsPage: true,
          plugin: "automation",
        },
        {
          id: "logs",
          name: "Logs",
          route: "adminPlugins.show.automation-logs",
          routeModels: ["automation"],
          plugin: "automation",
        },
      ],
    });
    PreloadStore.store("adminFeatures", {
      redirects: [
        {
          from: "/admin/plugins/automation/settings",
          to: "/admin/features/community/automation/automations",
        },
        {
          from: "/admin/plugins/automation/logs-settings",
          to: "/admin/features/community/automation/automations",
        },
        {
          from: "/admin/plugins/other/settings",
          to: "/admin/features/community/automation/automations",
        },
        {
          from: "/admin/plugins/automation/old",
          to: "/admin/features/community/automation/logs",
        },
      ],
    });
    resetAdminRedirects();

    assert.strictEqual(
      adminPageRedirectTarget("/admin/plugins/automation/settings", admin),
      "/admin/features/community/automation/automations"
    );
    assert.strictEqual(
      adminPageRedirectTarget("/admin/plugins/automation/logs-settings", admin),
      null,
      "not a settings page"
    );
    assert.strictEqual(
      adminPageRedirectTarget("/admin/plugins/other/settings", admin),
      null,
      "another plugin's settings page"
    );
    assert.strictEqual(
      adminPageRedirectTarget("/admin/plugins/automation/old", admin),
      null,
      "a tab opening a page that doesn't edit its settings"
    );
  });

  test("only follows an entry whose tab is registered", function (assert) {
    PreloadStore.store("adminFeatures", {
      redirects: [
        {
          from: "/admin/plugins/old-thing",
          to: "/admin/features/appearance/branding/nothing",
        },
        {
          from: "/admin/plugins/old-other",
          to: "/admin/features/appearance/branding/fonts",
        },
      ],
    });
    resetAdminRedirects();

    assert.strictEqual(
      adminPageRedirectTarget("/admin/plugins/old-thing", admin),
      null
    );
    assert.strictEqual(
      adminPageRedirectTarget("/admin/plugins/old-other", admin),
      "/admin/features/appearance/branding/fonts"
    );
  });
});
