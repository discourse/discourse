import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";
import { adminIaSections } from "discourse/admin/lib/admin-ia-registry";
import { resetAdminRedirects } from "discourse/admin/lib/admin-redirects";
import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";
import PreloadStore from "discourse/lib/preload-store";
import { addAdminFeature } from "discourse/tests/helpers/admin-ia-helpers";
import { logIn } from "discourse/tests/helpers/qunit-helpers";

// Redirects with their own tests below (their URLs carry an id, or they
// open a page of cards).
const TESTED_BELOW = [
  "adminWatchedWords.action",
  "adminConfig.login.authenticators",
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
function tabExists([itemId, tabId]) {
  return adminIaSections()
    .flatMap((section) => section.items)
    .find((item) => item.id === itemId && !item.shortcut)
    ?.tabs.some((tab) => !tabId || tab.id === tabId);
}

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

  // Every route that sends today's page to a feature tab, except the ones
  // tested below.
  function redirectingRoutes(owner) {
    // There's no public API listing the router's routes.
    // eslint-disable-next-line ember/no-private-routing-service
    const router = owner.lookup("router:main");
    // eslint-disable-next-line ember/no-private-routing-service
    return Object.keys(router._routerMicrolib.recognizer.names).filter(
      (name) =>
        owner.lookup(`route:${name}`) instanceof FeatureTabRedirectRoute &&
        !TESTED_BELOW.includes(name)
    );
  }

  test("today's pages open a feature tab that exists", function (assert) {
    logIn(this.owner).setProperties({ can_see_emails: true, can_see_ip: true });
    const params = {
      "adminUsersList.show": { filter: "new" },
      "adminCustomizeEmailStyle.edit": { field_name: "css" },
    };
    const names = redirectingRoutes(this.owner);
    assert.true(names.length > 90, "finds the redirecting routes");
    for (const name of names) {
      const target = open(this.owner, name, { params: params[name] });
      assert.true(tabExists(tabOf(target ?? "")), name);
    }
  });

  test("their parent routes don't redirect", function (assert) {
    const parents = new Set(
      redirectingRoutes(this.owner)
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
      "/admin/features/api-keys/api-keys?username=bot"
    );
  });

  test("the login providers page opens the providers' cards", function (assert) {
    assert.strictEqual(
      open(this.owner, "adminConfig.login.authenticators"),
      "/admin/features/login-and-authentication"
    );
  });

  test("watched word actions open their tab", function (assert) {
    const target = open(this.owner, "adminWatchedWords.action", {
      params: { action_id: "require_approval" },
    });

    assert.deepEqual(tabOf(target), ["watched-words", "require-approval"]);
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
        `/admin/features/mcp-server/${tab}`,
        name
      );
    }
  });

  test("a login provider's page opens its tab; a third-party one the map doesn't list stays", function (assert) {
    PreloadStore.store("adminFeatures", {
      redirects: [
        {
          from: "/admin/config/login-and-authentication/oidc",
          to: "/admin/features/openid-connect/settings",
        },
      ],
    });
    resetAdminRedirects();
    const name = "adminConfig.login.plugin-tab";

    assert.strictEqual(
      open(this.owner, name, { params: { wildcard: "oidc" } }),
      "/admin/features/openid-connect/settings"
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
          to: "/admin/features/automation/automations",
        },
      ],
    });
    resetAdminRedirects();
    const route = this.owner.lookup("route:adminPlugins.show.settings");
    const replaceWith = sinon.stub(route.router, "replaceWith");

    const to = routeInfo("adminPlugins.show.settings");
    route.beforeModel({
      intent: { url: "/admin/plugins/automation/settings" },
      to,
    });
    route.beforeModel({ intent: { url: "/admin/plugins/chat/settings" }, to });

    assert.deepEqual(replaceWith.args, [
      ["/admin/features/automation/automations"],
    ]);
    replaceWith.restore();
    PreloadStore.remove("adminFeatures");
    resetAdminRedirects();
  });

  test("a link to one setting on a plugin's settings page opens All settings, unless no feature shows the page", function (assert) {
    logIn(this.owner).set("admin", true);
    addAdminFeature({
      section: "community",
      item: { id: "sorted", name: "Sorted", plugin: "sorted" },
      tabs: [{ id: "settings", name: "Settings" }],
    });
    const settingLink = (plugin) => {
      const name = "adminPlugins.show.settings";
      const route = this.owner.lookup(`route:${name}`);
      const replaceWith = sinon.stub(route.router, "replaceWith");
      const to = { ...routeInfo(name), queryParams: { filter: "x" } };
      to.parent.params = { plugin_id: plugin };
      route.beforeModel({
        intent: { url: `/admin/plugins/${plugin}/settings?filter=x` },
        to,
      });
      const target = replaceWith.firstCall?.args[0];
      replaceWith.restore();
      return target;
    };

    assert.strictEqual(settingLink("sorted"), "/admin/all-settings?filter=x");
    assert.strictEqual(settingLink("unplaced"), undefined);
  });

  test("all categories open the Categories tab; a category type filters it", function (assert) {
    const name = "adminConfig.categoryManagement.type";

    assert.strictEqual(
      open(this.owner, name, { params: { category_type_id: "all" } }),
      "/admin/features/categories/categories"
    );
    assert.strictEqual(
      open(this.owner, name, { params: { category_type_id: "support" } }),
      "/admin/features/categories/categories?type=support"
    );
  });

  test("links that carry a filter keep it in the tab", function (assert) {
    const links = {
      "adminConfig.upcomingChanges": [
        { changeNamesFilter: "new_nav" },
        "/admin/features/updates/upcoming-changes?changeNamesFilter=new_nav",
      ],
      "admin.whatsNew": [
        { scrollTo: "new_nav" },
        "/admin/features/updates/what-s-new?scrollTo=new_nav",
      ],
      adminDashboard: [
        { range: "weekly" },
        "/admin/features/dashboard/highlights?range=weekly",
      ],
      "adminLogs.staffActionLogs": [
        { filters: { target_user: "bob" } },
        `/admin/features/logs-and-screening/staff-actions?filters=${encodeURIComponent('{"target_user":"bob"}')}`,
      ],
      "adminUsersList.show": [
        { username: "bob" },
        "/admin/features/users/all-users?list=new&username=bob",
        { filter: "new" },
      ],
      "adminCustomizeEmailStyle.edit": [
        {},
        "/admin/features/email-settings/appearance?field=css",
        { field_name: "css" },
      ],
      "adminSearchLogs.index": [
        { period: "weekly" },
        "/admin/features/logs-and-screening/search-logs?period=weekly",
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
