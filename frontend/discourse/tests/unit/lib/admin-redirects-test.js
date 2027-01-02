import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import {
  adminRedirectEntries,
  adminRedirectTarget,
  resetAdminRedirects,
} from "discourse/admin/lib/admin-redirects";
import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";
import { adminIaCoreSections } from "discourse/lib/admin-ia-sections";
import PreloadStore from "discourse/lib/preload-store";

// Redirect routes whose page stays for the URLs the map doesn't list (a
// third-party login provider).
const STAYS_UNLESS_LISTED = ["adminConfig.login.plugin-tab"];

// Admin URLs on main before the new navigation: every path of its admin
// route map, with sample values for the segments that pick a page.
const MAIN_ADMIN_URLS = [
  "/admin",
  "/admin/api",
  "/admin/api/keys",
  "/admin/api/keys/new",
  "/admin/api/keys/settings",
  "/admin/api/web_hooks",
  "/admin/api/web_hooks/new",
  "/admin/backups",
  "/admin/backups/logs",
  "/admin/backups/settings",
  "/admin/badges",
  "/admin/badges/settings",
  "/admin/config",
  "/admin/config/about",
  "/admin/config/analytics-and-seo",
  "/admin/config/category-management",
  "/admin/config/category-management/settings",
  "/admin/config/colors",
  "/admin/config/content",
  "/admin/config/content/posts-and-topics",
  "/admin/config/content/settings",
  "/admin/config/content/sharing",
  "/admin/config/content/stats-and-thresholds",
  "/admin/config/customize",
  "/admin/config/customize/components",
  "/admin/config/customize/theme-site-settings",
  "/admin/config/customize/themes",
  "/admin/config/developer",
  "/admin/config/emoji",
  "/admin/config/emoji/import",
  "/admin/config/emoji/new",
  "/admin/config/emoji/settings",
  "/admin/config/experimental",
  "/admin/config/files",
  "/admin/config/flags",
  "/admin/config/flags/new",
  "/admin/config/flags/settings",
  "/admin/config/fonts",
  "/admin/config/gifs",
  "/admin/config/group-permissions",
  "/admin/config/interface",
  "/admin/config/legal",
  "/admin/config/localization",
  "/admin/config/login-and-authentication",
  "/admin/config/login-and-authentication/authenticators",
  "/admin/config/login-and-authentication/discourse-id",
  "/admin/config/login-and-authentication/discourseconnect",
  "/admin/config/logo",
  "/admin/config/mcp",
  "/admin/config/mcp/access",
  "/admin/config/mcp/access/new",
  "/admin/config/mcp/activity",
  "/admin/config/mcp/authorizations",
  "/admin/config/mcp/capabilities",
  "/admin/config/mcp/clients",
  "/admin/config/mcp/clients/new",
  "/admin/config/mcp/settings",
  "/admin/config/navigation",
  "/admin/config/notifications",
  "/admin/config/onebox",
  "/admin/config/other",
  "/admin/config/permalinks",
  "/admin/config/permalinks/new",
  "/admin/config/permalinks/settings",
  "/admin/config/rate-limits",
  "/admin/config/search",
  "/admin/config/security",
  "/admin/config/site-admin",
  "/admin/config/spam",
  "/admin/config/trust-levels",
  "/admin/config/upcoming-changes",
  "/admin/config/user-defaults",
  "/admin/config/user-fields",
  "/admin/config/user-fields/new",
  "/admin/config/welcome-banner",
  "/admin/customize",
  "/admin/customize/colors",
  "/admin/customize/email_style",
  "/admin/customize/embedding",
  "/admin/customize/embedding/crawlers",
  "/admin/customize/embedding/new",
  "/admin/customize/embedding/posts_and_topics",
  "/admin/customize/embedding/settings",
  "/admin/customize/form-templates",
  "/admin/customize/form-templates/new",
  "/admin/customize/robots",
  "/admin/customize/site_texts",
  "/admin/customize/watched_words",
  "/admin/dashboard/site-traffic-explorer",
  "/admin/email",
  "/admin/email-logs",
  "/admin/email-logs/bounced",
  "/admin/email-logs/received",
  "/admin/email-logs/rejected",
  "/admin/email-logs/skipped",
  "/admin/email/advanced-test",
  "/admin/email/preview",
  "/admin/email/preview-digest",
  "/admin/email/server-settings",
  "/admin/email/templates",
  "/admin/groups",
  "/admin/groups/settings",
  "/admin/logs",
  "/admin/logs/screened_emails",
  "/admin/logs/screened_ip_addresses",
  "/admin/logs/screened_urls",
  "/admin/logs/search_logs",
  "/admin/logs/search_logs/term",
  "/admin/logs/staff_action_logs",
  "/admin/menu",
  "/admin/plugins",
  "/admin/problem-checks",
  "/admin/reports",
  "/admin/reports/dashboard-settings",
  "/admin/search",
  "/admin/section",
  "/admin/section/account",
  "/admin/site_settings",
  "/admin/users",
  "/admin/users/bots/new",
  "/admin/users/list",
  "/admin/users/settings",
  "/admin/whats-new",
  "/admin/users/list/active",
  "/admin/users/list/new",
  "/admin/users/list/staff",
  "/admin/users/list/suspended",
  "/admin/users/list/silenced",
  "/admin/users/list/bots",
  "/admin/site_settings/category/required",
  "/admin/site_settings/category/all_results",
  "/admin/customize/watched_words/action/block",
  "/admin/customize/watched_words/action/censor",
  "/admin/customize/themes",
  "/admin/customize/components",
  "/admin/config/login-and-authentication/github",
  "/admin/reports/signups",
  "/admin/users/2/sam",
  "/admin/users/2/sam/badges",
  "/admin/users/2/sam/tl3_requirements",
  "/admin/api/keys/12",
  "/admin/api/web_hooks/3",
  "/admin/api/web_hooks/3/edit",
  "/admin/badges/7",
  "/admin/badges/award/new",
];

// Today's detail pages → the route that opens them under their feature
// tab's URL.
const DETAIL_PAGES = {
  "/admin/users/2/sam": "adminUser.index",
  "/admin/users/2/sam/badges": "adminUser.badges",
  "/admin/users/2/sam/tl3_requirements": "adminUser.tl3Requirements",
  "/admin/users/bots/new": "adminBotsNew",
  "/admin/api/keys/12": "adminApiKey",
  "/admin/api/keys/new": "adminApiKeyNew",
  "/admin/api/web_hooks/3": "adminWebHook",
  "/admin/api/web_hooks/3/edit": "adminWebHookEdit",
  "/admin/api/web_hooks/new": "adminWebHookNew",
  "/admin/badges/7": "adminBadge",
  "/admin/badges/new": "adminBadge",
  "/admin/badges/award/7": "adminBadgeAward",
  "/admin/config/flags/new": "adminFlagNew",
  "/admin/config/flags/4": "adminFlag",
  "/admin/config/permalinks/new": "adminPermalinkNew",
  "/admin/config/permalinks/5": "adminPermalink",
  "/admin/config/user-fields/new": "adminUserFieldNew",
  "/admin/config/user-fields/6/edit": "adminUserFieldEdit",
  "/admin/customize/site_texts/title": "adminSiteTextEdit",
  "/admin/email/templates/user_notifications.mailing_list":
    "adminEmailTemplateEdit",
  "/admin/config/mcp/access/new": "adminMcpAccessNew",
  "/admin/config/mcp/access/41/edit": "adminMcpAccessEdit",
  "/admin/config/mcp/clients/new": "adminMcpClientNew",
  "/admin/config/mcp/clients/8": "adminMcpClient",
  "/admin/config/mcp/clients/8/edit": "adminMcpClientEdit",
  "/admin/customize/embedding/new": "adminEmbeddingHostNew",
  "/admin/customize/embedding/9": "adminEmbeddingHost",
  "/admin/customize/themes/7": "adminCustomizeThemes.show.index",
  "/admin/customize/themes/7/schema/links": "adminCustomizeThemes.show.schema",
  "/admin/customize/themes/7/common/scss/edit": "adminCustomizeThemes.edit",
  "/admin/customize/components/9": "adminCustomizeThemes.show.index",
  "/admin/reports/signups": "adminReport",
};

// A feature URL names a section, item and tab of the registry as declared
// (some features only show where they're available, e.g. Manage account);
// a `:name` tab is filled from the old URL. Any other URL is a route the app
// has.
// A section's page, a feature or one of its tabs, or another route.
function isPage(router, path) {
  const [, id, tabId] =
    path.match(/^\/admin\/features\/([^/]+)(?:\/([^/]+))?$/) ?? [];
  if (!id) {
    const name = router.recognize(path)?.name;
    return Boolean(name) && name !== "unknown";
  }
  const sections = adminIaCoreSections();
  const item = sections
    .flatMap((section) => section.items)
    .find((i) => i.id === id && !i.shortcut);
  if (!item) {
    return !tabId && sections.some((section) => section.id === id);
  }
  return (
    !tabId || tabId.startsWith(":") || item.tabs.some((t) => t.id === tabId)
  );
}

module("Unit | Lib | admin-redirects", function (hooks) {
  setupTest(hooks);

  hooks.afterEach(function () {
    PreloadStore.remove("adminFeatures");
    resetAdminRedirects();
  });

  test("an old path opens its new page with the visited query string", function (assert) {
    assert.strictEqual(
      adminRedirectTarget("/admin/api/keys/?username=sam"),
      "/admin/features/api-keys/api-keys?username=sam"
    );
    assert.strictEqual(adminRedirectTarget("/admin/api/keys/12/x"), null);
  });

  test("segments fill the target; the visited filter wins over the category", function (assert) {
    assert.strictEqual(
      adminRedirectTarget("/admin/site_settings/category/required"),
      "/admin/all-settings?filter=category%3Arequired"
    );
    assert.strictEqual(
      adminRedirectTarget(
        "/admin/site_settings/category/required?filter=title"
      ),
      "/admin/all-settings?filter=title"
    );
    assert.strictEqual(
      adminRedirectTarget("/admin/site_settings/category/all_results"),
      "/admin/all-settings"
    );
  });

  test("filter words params become words of the filter", function (assert) {
    assert.strictEqual(
      adminRedirectTarget(
        "/admin/site_settings?dependsOn=chat_enabled&filter=title"
      ),
      "/admin/all-settings?filter=depends_on%3Achat_enabled+title"
    );
  });

  test("a link to one setting of an old settings page opens All settings", function (assert) {
    assert.strictEqual(
      adminRedirectTarget("/admin/config/spam?filter=x&a=1"),
      "/admin/all-settings?filter=x"
    );
    assert.strictEqual(
      adminRedirectTarget("/admin/config/spam"),
      "/admin/features/spam/settings"
    );
  });

  test("plugins' entries come with the admin features", function (assert) {
    PreloadStore.store("adminFeatures", {
      redirects: [
        { from: "/admin/plugins/old-thing", to: "/admin/features/ai/thing" },
      ],
    });
    resetAdminRedirects();

    assert.strictEqual(
      adminRedirectTarget("/admin/plugins/old-thing"),
      "/admin/features/ai/thing"
    );
  });

  test("every core target is a page the app has", function (assert) {
    this.owner.setupRouter();
    const router = this.owner.lookup("service:router");

    for (const { from, to } of adminRedirectEntries()) {
      assert.true(isPage(router, to.split("?")[0]), `${from} → ${to}`);
    }
  });

  test("every admin URL on main still opens a page or has an entry", function (assert) {
    this.owner.setupRouter();
    const router = this.owner.lookup("service:router");

    for (const url of MAIN_ADMIN_URLS) {
      const name = router.recognize(url)?.name;
      const redirects =
        name === "adminRetired" ||
        (this.owner.lookup(`route:${name}`) instanceof
          FeatureTabRedirectRoute &&
          !STAYS_UNLESS_LISTED.includes(name));
      const covered = redirects ? Boolean(adminRedirectTarget(url)) : true;
      assert.true(covered, url);
    }
  });

  test("a detail page opens under its feature tab's URL", function (assert) {
    this.owner.setupRouter();
    const router = this.owner.lookup("service:router");
    const tabUrls = adminIaCoreSections().flatMap((section) =>
      section.items.flatMap((item) =>
        (item.tabs ?? []).flatMap((tab) =>
          (tab.details ?? []).map((route) => ({
            route,
            url: `/admin/features/${item.id}/${tab.id}/`,
          }))
        )
      )
    );

    for (const [url, route] of Object.entries(DETAIL_PAGES)) {
      const target = adminRedirectTarget(url);
      const owner = tabUrls.find(
        (t) => route === t.route || route.startsWith(`${t.route}.`)
      );

      const from = router.recognize(url)?.name;
      const redirects =
        from === "adminRetired" ||
        this.owner.lookup(`route:${from}`) instanceof FeatureTabRedirectRoute;
      assert.true(redirects, `${url} redirects in the app`);
      assert.strictEqual(router.recognize(target)?.name, route, url);
      assert.true(target.startsWith(owner?.url), `${target} is under its tab`);
    }
  });
});
