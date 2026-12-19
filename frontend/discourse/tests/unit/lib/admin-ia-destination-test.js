import { module, test } from "qunit";
import {
  firstTab,
  leavesAdmin,
  opensElsewhere,
  showsInPlace,
} from "discourse/admin/lib/admin-ia-destination";

module("Unit | Lib | admin-ia-destination", function () {
  test("tabs with settings render in place, the rest open today's page", function (assert) {
    const item = {
      id: "moderation",
      tabs: [
        { id: "elsewhere", route: "adminUsers" },
        { id: "settings", hasSettings: true, route: "adminConfig.flags" },
        { id: "nowhere" },
      ],
    };

    assert.true(opensElsewhere(item, item.tabs[0]));
    assert.false(opensElsewhere(item, item.tabs[1]));
    assert.false(opensElsewhere(item, item.tabs[2]), "no page to open");
    assert.strictEqual(firstTab(item).id, "elsewhere");
  });

  test("an Overview tab renders in place, even with a page of its own", function (assert) {
    const item = {
      id: "mcp-server",
      tabs: [
        { id: "overview", overview: true, route: "adminConfig.mcp.index" },
      ],
    };

    assert.false(opensElsewhere(item, item.tabs[0]));
  });

  test("a tab that embeds today's page shows it in place", function (assert) {
    const item = {
      id: "badges",
      tabs: [
        { id: "badges", route: "adminBadges" },
        { id: "settings", hasSettings: true },
        { id: "elsewhere", route: "adminUsers" },
      ],
    };

    assert.true(showsInPlace(item, item.tabs[0]));
    assert.false(opensElsewhere(item, item.tabs[0]));
    assert.true(showsInPlace(item, item.tabs[1]));
    assert.false(showsInPlace(item, item.tabs[2]));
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
  });

  test("a tab whose page is outside the admin says so", function (assert) {
    assert.true(leavesAdmin({ id: "error-logs", href: "/logs" }));
    assert.false(leavesAdmin({ id: "keys", href: "/admin/api/keys" }));
    assert.false(
      leavesAdmin({ id: "flags", route: "adminConfig.flags.index" })
    );
  });
});
