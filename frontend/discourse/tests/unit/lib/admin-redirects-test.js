import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import { ADMIN_IA_SECTIONS } from "discourse/admin/lib/admin-ia";
import {
  adminRedirectEntries,
  adminRedirectTarget,
  resetAdminRedirects,
} from "discourse/admin/lib/admin-redirects";
import PreloadStore from "discourse/lib/preload-store";

// A feature URL names a section, item and tab of the registry as declared
// (some features only show where they're available, e.g. Manage account);
// a `:name` tab is filled from the old URL. Any other URL is a route the app
// has.
function isPage(router, path) {
  const [, sectionId, itemId, tabId] =
    path.match(/^\/admin\/features\/([^/]+)(?:\/([^/]+))?(?:\/([^/]+))?$/) ??
    [];
  if (!sectionId) {
    const name = router.recognize(path)?.name;
    return Boolean(name) && name !== "unknown";
  }
  const section = ADMIN_IA_SECTIONS.find((s) => s.id === sectionId);
  const item = itemId ? section?.items.find((i) => i.id === itemId) : section;
  const tab =
    tabId && !tabId.startsWith(":")
      ? item?.tabs?.find((t) => t.id === tabId)
      : item;
  return Boolean(tab);
}

module("Unit | Lib | admin-redirects", function (hooks) {
  setupTest(hooks);

  hooks.afterEach(function () {
    PreloadStore.remove("adminFeatures");
    resetAdminRedirects();
  });

  test("an old path opens its new page with the visited query string", function (assert) {
    assert.strictEqual(
      adminRedirectTarget("/admin/api/keys/?username=sam"),
      "/admin/features/developers/api-keys/api-keys?username=sam"
    );
    assert.strictEqual(adminRedirectTarget("/admin/api/keys/12"), null);
  });

  test("segments fill the target; the visited filter wins over the category", function (assert) {
    assert.strictEqual(
      adminRedirectTarget("/admin/site_settings/category/required"),
      "/admin/all-settings?filter=category%3Arequired"
    );
    assert.strictEqual(
      adminRedirectTarget(
        "/admin/site_settings/category/required?filter=title"
      ),
      "/admin/all-settings?filter=title"
    );
    assert.strictEqual(
      adminRedirectTarget("/admin/site_settings/category/all_results"),
      "/admin/all-settings"
    );
  });

  test("filter words params become words of the filter", function (assert) {
    assert.strictEqual(
      adminRedirectTarget(
        "/admin/site_settings?dependsOn=chat_enabled&filter=title"
      ),
      "/admin/all-settings?filter=depends_on%3Achat_enabled+title"
    );
  });

  test("plugins' entries come with the admin features", function (assert) {
    PreloadStore.store("adminFeatures", {
      redirects: [
        { from: "/admin/plugins/old-thing", to: "/admin/features/ai/thing" },
      ],
    });
    resetAdminRedirects();

    assert.strictEqual(
      adminRedirectTarget("/admin/plugins/old-thing"),
      "/admin/features/ai/thing"
    );
  });

  test("every core target is a page the app has", function (assert) {
    this.owner.setupRouter();
    const router = this.owner.lookup("service:router");

    for (const { from, to } of adminRedirectEntries()) {
      assert.true(isPage(router, to.split("?")[0]), `${from} → ${to}`);
    }
  });
});
