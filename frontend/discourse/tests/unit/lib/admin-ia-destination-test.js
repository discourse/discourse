import { getOwner } from "@ember/owner";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import {
  featureTabHref,
  opensElsewhere,
  productUrl,
} from "discourse/admin/lib/admin-ia-destination";

module("Unit | Lib | admin-ia-destination", function (hooks) {
  setupTest(hooks);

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
  });

  test("a tab links to its place in the feature page, or to today's page", function (assert) {
    const router = getOwner(this).lookup("service:router");
    const item = {
      id: "moderation",
      tabs: [
        { id: "elsewhere", href: "/admin/users/list/active" },
        { id: "flags", route: "adminConfig.flags.index" },
      ],
    };

    assert.strictEqual(
      featureTabHref(router, "moderation", item, item.tabs[0]),
      "/admin/users/list/active"
    );
    assert.strictEqual(
      featureTabHref(router, "moderation", item, item.tabs[1]),
      "/admin/features/moderation/moderation/flags"
    );
  });

  test("a product opens its admin page of today", function (assert) {
    const router = getOwner(this).lookup("service:router");
    const item = {
      id: "workflows",
      workspace: true,
      tabs: [{ id: "settings" }, { id: "workflows", href: "/admin/workflows" }],
    };

    assert.strictEqual(productUrl(router, item), "/admin/workflows");
  });
});
