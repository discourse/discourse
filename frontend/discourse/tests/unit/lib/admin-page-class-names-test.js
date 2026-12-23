import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import { todaysRoute } from "discourse/admin/lib/admin-detail-routes";
import { adminIaSections } from "discourse/admin/lib/admin-ia-registry";
import {
  currentPageClassNames,
  pageClassNames,
} from "discourse/admin/lib/admin-page-class-names";

// Detail pages the new navigation shows at today's URL.
const TODAYS_PAGES = ["adminCustomizeThemes", "adminUser", "adminBotsNew"];

module("Unit | Lib | admin-page-class-names", function (hooks) {
  setupTest(hooks);

  function classesAt(owner, name, paramNames = []) {
    const router = owner.lookup("service:router");
    return currentPageClassNames({
      currentRoute: { name, params: {}, paramNames },
      recognize: (url) => router.recognize(url),
      urlFor: (...args) => router.urlFor(...args),
      _router: { currentPath: `admin.${name}` },
    }).join(" ");
  }

  test("a page shown in a tab has the classes of its route and parents", function (assert) {
    const router = this.owner.lookup("service:router");

    assert.deepEqual(
      pageClassNames(router, "adminUsersList.show", ["active"]),
      ["admin-users", "admin-users-list"]
    );
    assert.deepEqual(pageClassNames(router, undefined), []);
  });

  test("a detail page under a tab has the classes of today's page", function (assert) {
    assert.strictEqual(
      classesAt(this.owner, "adminBadge", ["badge_id"]),
      "admin-badges"
    );
    assert.strictEqual(
      classesAt(this.owner, "adminUserPage", ["user_id", "username"]),
      "admin-users admin-user"
    );
  });

  test("any other page has the classes of its own route", function (assert) {
    assert.strictEqual(
      classesAt(this.owner, "adminPlugins.show.live-dashboard"),
      "admin-plugins live-dashboard"
    );
  });

  test("every detail page of a core feature stands for one of today's", function (assert) {
    const details = adminIaSections()
      .flatMap((section) => section.items)
      .flatMap((item) => item.tabs ?? [])
      .flatMap((tab) => tab.details ?? []);
    const pages = [...new Set(details)];

    assert.true(pages.length > 20);
    assert.deepEqual(
      pages.filter((page) => !todaysRoute(page)),
      TODAYS_PAGES
    );
  });
});
