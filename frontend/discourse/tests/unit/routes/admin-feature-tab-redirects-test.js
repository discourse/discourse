import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";
import { adminIaSections } from "discourse/admin/lib/admin-ia-registry";
import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";
import {
  addAdminFeatureTab,
  resetAdminFeatures,
} from "discourse/lib/admin-ia-plugin-features";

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
  "adminEmailTemplates.index",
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
  "adminSiteText.index",
  "adminUserFields.index",
  "adminUsers.index",
  "adminUsersList.index",
  "adminUsersList.show",
  "adminWatchedWords.index",
  "adminWebHooks.index",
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
  "adminReports",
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
  "adminReports.index",
  "adminSearchLogs.index",
];

// A route's info with its parents', as the router builds it.
function routeInfo(name) {
  const parent = name.includes(".") && name.slice(0, name.lastIndexOf("."));
  return {
    name,
    params: {},
    queryParams: {},
    parent: parent ? routeInfo(parent) : undefined,
  };
}

// The tab a redirect's URL names.
const tabOf = (url) => url.split("?")[0].split("/").slice(3);

function tabExists([sectionId, itemId, tabId]) {
  return adminIaSections()
    .find((section) => section.id === sectionId)
    ?.items.find((item) => item.id === itemId)
    ?.tabs.some((tab) => tab.id === tabId);
}

module("Unit | Route | admin feature tab redirects", function (hooks) {
  setupTest(hooks);

  test("today's list pages open a feature tab that exists", function (assert) {
    for (const name of REDIRECTS) {
      const route = this.owner.lookup(`route:${name}`);
      assert.true(tabExists(route.featureTab), name);
    }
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

  test("the URL's query string comes along", function (assert) {
    const route = this.owner.lookup("route:adminApiKeys.index");
    const replaceWith = sinon.stub(route.router, "replaceWith");

    route.beforeModel({
      to: { queryParams: { username: "bot", order: null } },
    });

    assert.deepEqual(replaceWith.firstCall.args, [
      "/admin/features/developers/api-keys/api-keys?username=bot",
    ]);
  });

  test("watched word actions open their tab", function (assert) {
    const route = this.owner.lookup("route:adminWatchedWords.action");
    const replaceWith = sinon.stub(route.router, "replaceWith");

    route.beforeModel({
      to: { params: { action_id: "require_approval" }, queryParams: {} },
    });

    assert.deepEqual(tabOf(replaceWith.firstCall.args[0]), [
      "moderation",
      "watched-words",
      "require-approval",
    ]);
  });

  test("settings pages open the tab that covers them", function (assert) {
    for (const parent of COVERED_SETTINGS) {
      const name = `${parent}.${parent === "adminReports" ? "dashboardSettings" : "settings"}`;
      const route =
        this.owner.lookup(`route:${parent}`) instanceof FeatureTabRedirectRoute
          ? this.owner.lookup(`route:${parent}`)
          : this.owner.lookup(`route:${name}`);
      const replaceWith = sinon.stub(route.router, "replaceWith");

      route.beforeModel({
        to: { name, params: {}, queryParams: {}, parent: { name: parent } },
      });

      assert.true(tabExists(tabOf(replaceWith.firstCall.args[0])), name);
      replaceWith.restore();
    }
  });

  test("pages a tab renders open that tab", function (assert) {
    for (const name of COVERED_PAGES) {
      const route = this.owner.lookup(`route:${name}`);
      const replaceWith = sinon.stub(route.router, "replaceWith");

      route.beforeModel({ to: routeInfo(name) });

      assert.true(tabExists(tabOf(replaceWith.firstCall.args[0])), name);
      replaceWith.restore();
    }
  });

  test("MCP server's lists open their own tabs", function (assert) {
    const tabs = {
      "adminConfig.mcp.index": "overview",
      "adminConfig.mcp.access.index": "access",
      "adminConfig.mcp.clients.index": "oauth-clients",
    };
    for (const [name, tab] of Object.entries(tabs)) {
      const route = this.owner.lookup(`route:${name}`);
      const replaceWith = sinon.stub(route.router, "replaceWith");

      route.beforeModel({ to: routeInfo(name) });

      assert.strictEqual(
        replaceWith.firstCall.args[0],
        `/admin/features/developers/mcp-server/${tab}`,
        name
      );
      replaceWith.restore();
    }
  });

  test("a login provider's page opens its tab; a third-party one without a tab stays", function (assert) {
    addAdminFeatureTab({
      section: "login-and-authentication",
      item: "single-sign-on",
      tab: {
        id: "openid-connect",
        route: "adminConfig.login.plugin-tab",
        routeModels: ["oidc"],
      },
    });
    const route = this.owner.lookup("route:adminConfig.login.plugin-tab");
    const replaceWith = sinon.stub(route.router, "replaceWith");
    const to = (wildcard) => ({
      ...routeInfo("adminConfig.login.plugin-tab"),
      params: { wildcard },
    });

    route.beforeModel({ to: to("oidc") });
    route.beforeModel({ to: to("saml") });

    assert.deepEqual(replaceWith.args, [
      [
        "/admin/features/login-and-authentication/single-sign-on/openid-connect",
      ],
    ]);
    resetAdminFeatures();
  });

  test("all categories open the Categories tab; a category type stays", function (assert) {
    const route = this.owner.lookup(
      "route:adminConfig.categoryManagement.type"
    );
    const replaceWith = sinon.stub(route.router, "replaceWith");
    const to = (category_type_id) => ({
      ...routeInfo("adminConfig.categoryManagement.type"),
      params: { category_type_id },
    });

    route.beforeModel({ to: to("all") });
    route.beforeModel({ to: to("support") });

    assert.deepEqual(replaceWith.args, [
      ["/admin/features/spaces/discussion/categories"],
    ]);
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
        "/admin/features/members/users/all-users?username=bob&list=new",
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
      const route = this.owner.lookup(`route:${name}`);
      const replaceWith = sinon.stub(route.router, "replaceWith");

      route.beforeModel({ to: { ...routeInfo(name), queryParams, params } });

      assert.strictEqual(replaceWith.firstCall.args[0], url, name);
      replaceWith.restore();
    }
  });
});
