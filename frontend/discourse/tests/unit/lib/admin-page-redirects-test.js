import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import { adminPageRedirectTarget } from "discourse/admin/lib/admin-page-redirects";
import { resetAdminRedirects } from "discourse/admin/lib/admin-redirects";
import PreloadStore from "discourse/lib/preload-store";

module("Unit | Lib | admin-page-redirects", function (hooks) {
  setupTest(hooks);

  hooks.afterEach(function () {
    PreloadStore.remove("adminFeatures");
    resetAdminRedirects();
  });

  const admin = { admin: true, staff: true };

  test("follows the map to a feature tab that lists its settings in place", function (assert) {
    assert.strictEqual(
      adminPageRedirectTarget("/admin/config/logo?x=1", admin),
      "/admin/features/appearance/branding/logo?x=1"
    );
    assert.strictEqual(
      adminPageRedirectTarget("/admin/config/interface/", admin),
      "/admin/features/appearance/interface-and-layout/settings"
    );
  });

  test("follows the map to a tab with the query the tab reads", function (assert) {
    assert.strictEqual(
      adminPageRedirectTarget(
        "/admin/config/category-management/support",
        admin
      ),
      "/admin/features/spaces/discussion/categories?type=support"
    );

    PreloadStore.store("adminFeatures", {
      redirects: [
        {
          from: "/admin/plugins/old-sorted",
          to: "/admin/features/spaces/discussion/categories?sort=x",
        },
        {
          from: "/admin/plugins/old-typed",
          to: "/admin/features/appearance/branding/logo?type=x",
        },
      ],
    });
    resetAdminRedirects();

    assert.strictEqual(
      adminPageRedirectTarget("/admin/plugins/old-sorted", admin),
      null,
      "a query the tab doesn't read"
    );
    assert.strictEqual(
      adminPageRedirectTarget("/admin/plugins/old-typed", admin),
      null,
      "another tab's query"
    );
  });

  test("follows the site settings pages to All settings", function (assert) {
    assert.strictEqual(
      adminPageRedirectTarget("/admin/site_settings?dependsOn=x", admin),
      "/admin/all-settings?filter=depends_on%3Ax"
    );
    assert.strictEqual(
      adminPageRedirectTarget("/admin/site_settings/category/required", admin),
      "/admin/all-settings?filter=category%3Arequired"
    );
    assert.strictEqual(
      adminPageRedirectTarget("/admin/search?filter=x", admin),
      null,
      "the admin search page stays"
    );
  });

  test("leaves other old URLs to today's routes", function (assert) {
    // The tab opens today's page.
    assert.strictEqual(adminPageRedirectTarget("/admin/badges", admin), null);
    // A detail page under a tab.
    assert.strictEqual(
      adminPageRedirectTarget("/admin/users/1/sam", admin),
      null
    );
    // The target adds a query no tab reads yet.
    assert.strictEqual(
      adminPageRedirectTarget("/admin/users/list/new", admin),
      null
    );
    // Not in the map.
    assert.strictEqual(
      adminPageRedirectTarget("/admin/customize/site_texts/js.foo", admin),
      null
    );
  });

  test("only follows an entry whose tab is registered", function (assert) {
    PreloadStore.store("adminFeatures", {
      redirects: [
        {
          from: "/admin/plugins/old-thing",
          to: "/admin/features/appearance/branding/nothing",
        },
        {
          from: "/admin/plugins/old-other",
          to: "/admin/features/appearance/branding/fonts",
        },
      ],
    });
    resetAdminRedirects();

    assert.strictEqual(
      adminPageRedirectTarget("/admin/plugins/old-thing", admin),
      null
    );
    assert.strictEqual(
      adminPageRedirectTarget("/admin/plugins/old-other", admin),
      "/admin/features/appearance/branding/fonts"
    );
  });
});
