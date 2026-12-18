import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";
import { adminIaSections } from "discourse/admin/lib/admin-ia-registry";
import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";

const REDIRECTS = [
  "adminApiKeys.index",
  "adminApiKeys.settings",
  "admin.backups.index",
  "admin.backups.logs",
  "admin.backups.settings",
  "adminBadges.index",
  "adminConfig.flags.index",
  "adminConfig.flags.settings",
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
  "adminConfig.spam",
  "adminConfig.trustLevels",
  "adminConfig.userDefaults",
  "adminReports",
];

// Pages a tab names as its route.
const COVERED_PAGES = [
  "adminConfig.adminWelcomeBanner",
  "adminConfig.fonts",
  "adminCustomizeRobotsTxt",
];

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
      REDIRECTS.map((name) => name.slice(0, name.lastIndexOf(".")))
    );
    for (const name of parents) {
      const route = this.owner.lookup(`route:${name}`);
      assert.false(route instanceof FeatureTabRedirectRoute, name);
    }
  });

  test("the URL's query params come along and the others are cleared", function (assert) {
    const route = this.owner.lookup("route:adminApiKeys.index");
    const replaceWith = sinon.stub(route.router, "replaceWith");

    route.beforeModel({ to: { queryParams: { username: "bot" } } });

    const [, ...tab] = replaceWith.firstCall.args;
    assert.deepEqual(tab.slice(0, 3), ["developers", "api-keys", "api-keys"]);
    assert.strictEqual(tab[3].queryParams.username, "bot");
    assert.strictEqual(tab[3].queryParams.order, null, "clears the others");
  });

  test("watched word actions open their tab", function (assert) {
    const route = this.owner.lookup("route:adminWatchedWords.action");
    const replaceWith = sinon.stub(route.router, "replaceWith");

    route.beforeModel({
      to: { params: { action_id: "require_approval" }, queryParams: {} },
    });

    assert.deepEqual(replaceWith.firstCall.args.slice(0, 4), [
      "adminFeatures.item.tab",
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

      assert.true(tabExists(replaceWith.firstCall.args.slice(1, 4)), name);
      replaceWith.restore();
    }
  });

  test("pages a tab renders open that tab", function (assert) {
    for (const name of COVERED_PAGES) {
      const route = this.owner.lookup(`route:${name}`);
      const replaceWith = sinon.stub(route.router, "replaceWith");

      route.beforeModel({ to: { name, params: {}, queryParams: {} } });

      assert.true(tabExists(replaceWith.firstCall.args.slice(1, 4)), name);
      replaceWith.restore();
    }
  });
});
