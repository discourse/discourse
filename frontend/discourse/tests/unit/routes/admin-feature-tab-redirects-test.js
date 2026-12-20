import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";
import { adminIaSections } from "discourse/admin/lib/admin-ia-registry";
import { resetAdminRedirects } from "discourse/admin/lib/admin-redirects";
import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";
import PreloadStore from "discourse/lib/preload-store";

const REDIRECTS = [
  "adminApiKeys.index",
  "adminApiKeys.settings",
  "admin.backups.index",
  "admin.backups.logs",
  "admin.backups.settings",
  "adminBadges.index",
  "adminConfig.customize.components",
  "adminConfig.customize.index",
  "adminConfig.customize.themeSiteSettings",
  "adminConfig.customize.themes",
  "adminConfig.flags.index",
  "adminConfig.flags.settings",
  "adminCustomizeEmailStyle.edit",
  "adminCustomizeEmailStyle.index",
  "adminCustomizeFormTemplates.index",
  "adminEmail.advancedTest",
  "adminEmail.previewDigest",
  "adminEmail.previewDigestLegacy",
  "adminEmail.serverSettings",
  "adminEmail.settings",
  "adminEmailTemplates",
  "adminEmailLogs.bounced",
  "adminEmailLogs.received",
  "adminEmailLogs.rejected",
  "adminEmailLogs.sent",
  "adminEmailLogs.skipped",
  "adminEmojis.index",
  "adminGroups.index",
  "adminGroups.settings",
  "adminEmojis.settings",
  "adminPermalinks.index",
  "adminPermalinks.settings",
  "adminProblemChecks.index",
  "adminSiteText",
  "adminUserFields.index",
  "adminUsers.index",
  "adminUsersList.index",
  "adminUsersList.show",
  "adminWatchedWords.index",
  "adminWebHooks",
  "adminAnalytics",
  "adminConfig.content.categoriesAndTags",
  "adminConfig.content.postsAndTopics",
  "adminConfig.content.sharing",
  "adminConfig.content.statsAndThresholds",
  "adminConfig.developer",
  "adminConfig.experimental",
  "adminConfig.files",
  "adminConfig.gifs",
  "adminConfig.groupPermissions",
  "adminConfig.legal",
  "adminConfig.localization",
  "adminConfig.logo",
  "adminConfig.navigation",
  "adminConfig.notifications",
  "adminConfig.onebox",
  "adminConfig.rate-limits",
  "adminConfig.search",
  "adminConfig.security",
  "adminConfig.spam",
  "adminConfig.trustLevels",
];

// Settings pages that open the tab covering them in the registry.
const COVERED_SETTINGS = [
  "adminAnalytics",
  "adminBadges",
  "adminConfig.content",
  "adminEmbedding",
  "adminUsers",
  "adminConfig.developer",
  "adminConfig.experimental",
  "adminConfig.files",
  "adminConfig.gifs",
  "adminConfig.groupPermissions",
  "adminConfig.interface",
  "adminConfig.legal",
  "adminConfig.localization",
  "adminConfig.logo",
  "adminConfig.navigation",
  "adminConfig.notifications",
  "adminConfig.onebox",
  "adminConfig.rate-limits",
  "adminConfig.search",
  "adminConfig.security",
  "adminConfig.siteAdmin",
  "adminConfig.spam",
  "adminConfig.trustLevels",
  "adminConfig.userDefaults",
];

// Pages a tab names as its route.
const COVERED_PAGES = [
  "admin.whatsNew",
  "adminConfig.about",
  "adminConfig.adminWelcomeBanner",
  "adminConfig.categoryManagement.index",
  "adminConfig.categoryManagement.settings",
  "adminConfig.colorPalettes.index",
  "adminConfig.fonts",
  "adminConfig.login.authenticators",
  "adminConfig.login.discourse-id",
  "adminConfig.login.discourseconnect",
  "adminConfig.login.settings",
  "adminConfig.mcp.access.index",
  "adminConfig.mcp.activity",
  "adminConfig.mcp.authorizations",
  "adminConfig.mcp.capabilities",
  "adminConfig.mcp.clients.index",
  "adminConfig.mcp.index",
  "adminConfig.mcp.settings",
  "adminConfig.upcomingChanges",
  "adminCustomizeRobotsTxt",
  "adminDashboard",
  "adminEmbedding.crawlers",
  "adminEmbedding.index",
  "adminEmbedding.postsAndTopics",
  "adminLogs.index",
  "adminLogs.screenedEmails",
  "adminLogs.screenedIpAddresses",
  "adminLogs.screenedUrls",
  "adminLogs.staffActionLogs",
  "adminPlugins.index",
  "adminReports",
  "adminSearchLogs.index",
];

// Redirects with their own tests below (their URLs carry an id).
const TESTED_BELOW = [
  "adminWatchedWords.action",
  "adminConfig.login.plugin-tab",
  "adminPlugins.show.settings",
  "adminConfig.categoryManagement.type",
];

// A route's info with its parents', as the router builds it.
function routeInfo(name, params = {}) {
  const parent = name.includes(".") && name.slice(0, name.lastIndexOf("."));
  return {
    name,
    params,
    paramNames: Object.keys(params),
    queryParams: {},
    parent: parent ? routeInfo(parent) : undefined,
  };
}

// The tab a redirect's URL names.
const tabOf = (url) => url.split("?")[0].split("/").slice(3);

// A feature without a tab opens its first one.
function tabExists([sectionId, itemId, tabId]) {
  return adminIaSections()
    .find((section) => section.id === sectionId)
    ?.items.find((item) => item.id === itemId)
    ?.tabs.some((tab) => !tabId || tab.id === tabId);
}

const settingsRoute = (parent) => `${parent}.settings`;

module("Unit | Route | admin feature tab redirects", function (hooks) {
  setupTest(hooks);

  hooks.beforeEach(function () {
    this.owner.setupRouter();
  });

  // Opens the route the way a link naming it does; returns where it went.
  function open(owner, name, { params = {}, queryParams = {} } = {}) {
    const route = owner.lookup(`route:${name}`);
    const replaceWith = sinon.stub(route.router, "replaceWith");
    route.beforeModel({ to: { ...routeInfo(name, params), queryParams } });
    const target = replaceWith.firstCall?.args[0];
    replaceWith.restore();
    return target;
  }

  test("today's pages open a feature tab that exists", function (assert) {
    const params = {
      "adminUsersList.show": { filter: "new" },
      "adminCustomizeEmailStyle.edit": { field_name: "css" },
    };
    const names = [
      ...REDIRECTS,
      ...COVERED_SETTINGS.map(settingsRoute),
      ...COVERED_PAGES,
    ];
    for (const name of names) {
      const redirecting =
        this.owner.lookup(`route:${name}`) instanceof FeatureTabRedirectRoute
          ? name
          : name.slice(0, name.lastIndexOf("."));
      const target = open(this.owner, redirecting, { params: params[name] });
      assert.true(tabExists(tabOf(target ?? "")), name);
    }
  });

  test("every route that redirects to a tab is listed above", function (assert) {
    // There's no public API listing the router's routes.
    // eslint-disable-next-line ember/no-private-routing-service
    const router = this.owner.lookup("router:main");
    // eslint-disable-next-line ember/no-private-routing-service
    const names = Object.keys(router._routerMicrolib.recognizer.names);
    const listed = new Set([
      ...REDIRECTS,
      ...COVERED_SETTINGS.map(settingsRoute),
      ...COVERED_PAGES,
      ...TESTED_BELOW,
    ]);
    const unlisted = names.filter(
      (name) =>
        this.owner.lookup(`route:${name}`) instanceof FeatureTabRedirectRoute &&
        !listed.has(name)
    );

    assert.deepEqual(unlisted, []);
  });

  test("their parent routes don't redirect", function (assert) {
    const parents = new Set(
      [...REDIRECTS, ...COVERED_PAGES]
        .filter((name) => name.includes("."))
        .map((name) => name.slice(0, name.lastIndexOf(".")))
    );
    for (const name of parents) {
      const route = this.owner.lookup(`route:${name}`);
      assert.false(route instanceof FeatureTabRedirectRoute, name);
    }
  });

  test("the query string comes along", function (assert) {
    assert.strictEqual(
      open(this.owner, "adminApiKeys.index", {
        queryParams: { username: "bot", order: null },
      }),
      "/admin/features/developers/api-keys/api-keys?username=bot"
    );
  });

  test("watched word actions open their tab", function (assert) {
    const target = open(this.owner, "adminWatchedWords.action", {
      params: { action_id: "require_approval" },
    });

    assert.deepEqual(tabOf(target), [
      "moderation",
      "watched-words",
      "require-approval",
    ]);
  });

  test("MCP server's lists open their own tabs", function (assert) {
    const tabs = {
      "adminConfig.mcp.index": "overview",
      "adminConfig.mcp.access.index": "access",
      "adminConfig.mcp.clients.index": "oauth-clients",
    };
    for (const [name, tab] of Object.entries(tabs)) {
      assert.strictEqual(
        open(this.owner, name),
        `/admin/features/developers/mcp-server/${tab}`,
        name
      );
    }
  });

  test("a login provider's page opens its tab; a third-party one the map doesn't list stays", function (assert) {
    PreloadStore.store("adminFeatures", {
      redirects: [
        {
          from: "/admin/config/login-and-authentication/oidc",
          to: "/admin/features/login-and-authentication/single-sign-on/openid-connect",
        },
      ],
    });
    resetAdminRedirects();
    const name = "adminConfig.login.plugin-tab";

    assert.strictEqual(
      open(this.owner, name, { params: { wildcard: "oidc" } }),
      "/admin/features/login-and-authentication/single-sign-on/openid-connect"
    );
    assert.strictEqual(
      open(this.owner, name, { params: { wildcard: "saml" } }),
      undefined
    );

    PreloadStore.remove("adminFeatures");
    resetAdminRedirects();
  });

  test("a plugin's settings page without a tab of its own opens where the map says", function (assert) {
    PreloadStore.store("adminFeatures", {
      redirects: [
        {
          from: "/admin/plugins/automation/settings",
          to: "/admin/features/community/automation/automations",
        },
      ],
    });
    resetAdminRedirects();
    const route = this.owner.lookup("route:adminPlugins.show.settings");
    const replaceWith = sinon.stub(route.router, "replaceWith");

    route.beforeModel({
      intent: { url: "/admin/plugins/automation/settings" },
    });
    route.beforeModel({ intent: { url: "/admin/plugins/chat/settings" } });

    assert.deepEqual(replaceWith.args, [
      ["/admin/features/community/automation/automations"],
    ]);
    replaceWith.restore();
    PreloadStore.remove("adminFeatures");
    resetAdminRedirects();
  });

  test("all categories open the Categories tab; a category type filters it", function (assert) {
    const name = "adminConfig.categoryManagement.type";

    assert.strictEqual(
      open(this.owner, name, { params: { category_type_id: "all" } }),
      "/admin/features/spaces/discussion/categories"
    );
    assert.strictEqual(
      open(this.owner, name, { params: { category_type_id: "support" } }),
      "/admin/features/spaces/discussion/categories?type=support"
    );
  });

  test("links that carry a filter keep it in the tab", function (assert) {
    const links = {
      "adminConfig.upcomingChanges": [
        { changeNamesFilter: "new_nav" },
        "/admin/features/site/updates/upcoming-changes?changeNamesFilter=new_nav",
      ],
      "admin.whatsNew": [
        { scrollTo: "new_nav" },
        "/admin/features/site/updates/what-s-new?scrollTo=new_nav",
      ],
      adminDashboard: [
        { range: "weekly" },
        "/admin/features/analytics/dashboard/highlights?range=weekly",
      ],
      "adminLogs.staffActionLogs": [
        { filters: { target_user: "bob" } },
        `/admin/features/moderation/logs-and-screening/staff-actions?filters=${encodeURIComponent('{"target_user":"bob"}')}`,
      ],
      "adminUsersList.show": [
        { username: "bob" },
        "/admin/features/members/users/all-users?list=new&username=bob",
        { filter: "new" },
      ],
      "adminCustomizeEmailStyle.edit": [
        {},
        "/admin/features/site/email-settings/appearance?field=css",
        { field_name: "css" },
      ],
      "adminSearchLogs.index": [
        { period: "weekly" },
        "/admin/features/moderation/logs-and-screening/search-logs?period=weekly",
      ],
    };
    for (const [name, [queryParams, url, params = {}]] of Object.entries(
      links
    )) {
      assert.strictEqual(
        open(this.owner, name, { params, queryParams }),
        url,
        name
      );
    }
  });
});
