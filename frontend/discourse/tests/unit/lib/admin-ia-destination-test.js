import { module, test } from "qunit";
import {
  firstTab,
  jumpsOut,
  leavesAdmin,
  opensElsewhere,
} from "discourse/admin/lib/admin-ia-destination";

module("Unit | Lib | admin-ia-destination", function () {
  test("tabs with an embedded page render in place", function (assert) {
    const item = {
      id: "moderation",
      tabs: [
        { id: "elsewhere", route: "adminUsers" },
        { id: "flags", route: "adminConfig.flags.index" },
      ],
    };

    assert.true(opensElsewhere(item, item.tabs[0]));
    assert.false(opensElsewhere(item, item.tabs[1]));
    assert.strictEqual(firstTab(item).id, "elsewhere");
  });

  test("a login provider's settings page renders in its tab", function (assert) {
    const item = { id: "login-providers" };
    const provider = {
      id: "oauth2",
      hasSettings: true,
      route: "adminConfig.login.plugin-tab",
      routeModels: ["oauth2"],
    };
    const other = { id: "tags", hasSettings: true, href: "/tag_groups" };

    assert.false(jumpsOut(item, provider), "no Manage button");
    assert.false(opensElsewhere(item, provider));
    assert.true(jumpsOut(item, other));
  });

  test("a tab that replaces today's page has no Manage button", function (assert) {
    const item = { id: "ads" };
    const dfp = {
      id: "dfp-gam",
      hasSettings: true,
      route: "adminPlugins.show.dfpSettings",
      routeModels: ["discourse-adplugin"],
      replacesPage: true,
    };

    assert.false(jumpsOut(item, dfp));
    assert.false(opensElsewhere(item, dfp));
  });

  test("a tab whose page edits its settings opens that page", function (assert) {
    const item = { id: "summaries" };
    const editor = {
      id: "settings",
      hasSettings: true,
      settingsPage: true,
      route: "adminPlugins.show.discourse-ai-features.edit",
      routeModels: ["discourse-ai", "summarization"],
    };

    assert.true(opensElsewhere(item, editor));
    assert.false(jumpsOut(item, editor), "no Manage button");
  });

  test("a tab whose page is outside the admin says so", function (assert) {
    assert.true(leavesAdmin({ id: "error-logs", href: "/logs" }));
    assert.false(leavesAdmin({ id: "keys", href: "/admin/api/keys" }));
    assert.false(
      leavesAdmin({ id: "flags", route: "adminConfig.flags.index" })
    );
  });
});
