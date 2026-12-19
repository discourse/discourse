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

  test("follows the map to a feature tab that shows a page in place", function (assert) {
    const lists = {
      "/admin/reports": "/admin/features/analytics/reports/reports",
      "/admin/plugins": "/admin/features/advanced/plugins/settings",
      "/admin/customize/form-templates":
        "/admin/features/community/composer/form-templates",
      "/admin/config/user-fields":
        "/admin/features/members/user-fields/user-fields",
      "/admin/config/permalinks":
        "/admin/features/site/tracking-and-seo/permalinks",
      "/admin/config/flags": "/admin/features/moderation/moderation/flags",
      "/admin/badges": "/admin/features/members/badges/badges",
      "/admin/api/keys": "/admin/features/developers/api-keys/api-keys",
      "/admin/api/web_hooks": "/admin/features/developers/webhooks/settings",
      "/admin/config/emoji":
        "/admin/features/community/emoji-and-reactions/emoji",
      "/admin/email/templates": "/admin/features/site/email-settings/templates",
      "/admin/config/mcp": "/admin/features/developers/mcp-server/overview",
      "/admin/config/colors":
        "/admin/features/appearance/branding/color-palettes",
    };

    Object.entries(lists).forEach(([url, target]) =>
      assert.strictEqual(adminPageRedirectTarget(url, admin), target, url)
    );
  });

  test("follows the map to a detail page the router serves under the tab", function (assert) {
    const routes = {
      "/admin/features/members/badges/badges/5": "adminBadge",
      "/admin/features/developers/api-keys/api-keys/new": "adminApiKeyNew",
      "/admin/features/appearance/branding/color-palettes/1":
        "adminColorPalette",
      "/admin/features/site/email-settings/templates/x": "unknown",
    };
    const router = { recognize: (url) => ({ name: routes[url] }) };

    assert.strictEqual(
      adminPageRedirectTarget("/admin/badges/5", admin, router),
      "/admin/features/members/badges/badges/5"
    );
    assert.strictEqual(
      adminPageRedirectTarget("/admin/api/keys/new", admin, router),
      "/admin/features/developers/api-keys/api-keys/new"
    );
    assert.strictEqual(
      adminPageRedirectTarget("/admin/config/colors/1", admin, router),
      "/admin/features/appearance/branding/color-palettes/1"
    );
    assert.strictEqual(
      adminPageRedirectTarget("/admin/email/templates/x", admin, router),
      null,
      "a detail page the router doesn't serve under the tab"
    );
    assert.strictEqual(
      adminPageRedirectTarget("/admin/badges/5", admin),
      null,
      "without a router"
    );
  });

  test("leaves the form templates page while its tab is hidden", function (assert) {
    this.owner.lookup("service:site-settings").enable_form_templates = false;

    assert.strictEqual(
      adminPageRedirectTarget("/admin/customize/form-templates", admin),
      null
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
    assert.strictEqual(adminPageRedirectTarget("/admin/groups", admin), null);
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
