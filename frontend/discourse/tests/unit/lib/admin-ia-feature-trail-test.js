import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import { routeFeatureTrail } from "discourse/admin/lib/admin-ia-feature-trail";

module("Unit | Lib | admin IA feature trail", function (hooks) {
  setupTest(hooks);

  hooks.beforeEach(function () {
    this.context = {
      currentUser: { staff: true, admin: true },
      siteSettings: { admin_new_navigation: true },
    };
  });

  test("a parent page gets the trail of the feature owning its children", function (assert) {
    const found = routeFeatureTrail("adminBadges", this.context);

    assert.strictEqual(
      `${found.section.id}/${found.item.id}`,
      "members/badges"
    );
    assert.deepEqual(
      found.crumbs.map((crumb) => crumb.path),
      ["/admin/features/members", "/admin/features/members/badges"]
    );
  });

  test("child routes on several tabs of one feature", function (assert) {
    const owner = (route) => {
      const found = routeFeatureTrail(route, this.context);
      return `${found?.section.id}/${found?.item.id}`;
    };

    assert.strictEqual(owner("adminLogs"), "moderation/logs-and-screening");
    assert.strictEqual(owner("adminEmailLogs"), "advanced/email-logs");
    assert.strictEqual(owner("admin.backups"), "advanced/backups");
  });

  test("no trail when several features own the children", function (assert) {
    assert.strictEqual(
      routeFeatureTrail("adminConfig.login", this.context),
      undefined
    );
  });

  test("no trail while the new navigation is off", function (assert) {
    this.context.siteSettings.admin_new_navigation = false;

    assert.strictEqual(
      routeFeatureTrail("adminBadges", this.context),
      undefined
    );
  });
});
