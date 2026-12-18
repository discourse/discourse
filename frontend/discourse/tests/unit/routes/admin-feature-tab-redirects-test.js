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
  "adminEmail.advancedTest",
  "adminEmail.previewDigest",
  "adminEmail.previewDigestLegacy",
  "adminEmail.serverSettings",
  "adminEmail.settings",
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
  "adminUserFields.index",
  "adminWatchedWords.index",
  "adminWebHooks.index",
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

  test("the query params come along", function (assert) {
    const route = this.owner.lookup("route:adminApiKeys.index");
    const replaceWith = sinon.stub(route.router, "replaceWith");

    route.beforeModel({ to: { queryParams: { username: "bot" } } });

    assert.deepEqual(replaceWith.firstCall.args, [
      "adminFeatures.item.tab",
      "developers",
      "api-keys",
      "api-keys",
      { queryParams: { username: "bot" } },
    ]);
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
});
