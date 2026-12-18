import { module, test } from "qunit";
import {
  firstTab,
  jumpsOut,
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
});
