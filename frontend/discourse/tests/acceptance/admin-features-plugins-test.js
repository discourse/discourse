import { currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

acceptance("Admin - Plugins feature, new navigation on", function (needs) {
  needs.user({ admin: true });
  needs.settings({ admin_new_navigation: true });
  needs.pretender((server, helper) => {
    server.get("/admin/plugins", () =>
      helper.response({
        plugins: [
          {
            id: "some-test-plugin",
            name: "some-test-plugin",
            humanized_name: "Some test plugin",
            about: "Plugin description",
            version: "0.1",
            url: "https://example.com",
            enabled: true,
            is_official: true,
          },
        ],
      })
    );
    server.get("/admin/features/registry.json", () =>
      helper.response({
        adminFeatures: { features: [], tabs: [], redirects: [] },
        adminTabSettings: {},
      })
    );
  });

  test("the Plugins tab lists the installed plugins", async function (assert) {
    await visit("/admin/features/advanced/plugins");

    assert.strictEqual(
      currentURL(),
      "/admin/features/advanced/plugins/settings"
    );
    assert
      .dom(".admin-feature-tab .admin-plugins-list .d-table__body tr")
      .exists({ count: 1 });
    assert.dom(".admin-feature-tab__page").doesNotExist();
  });

  test("today's plugins page URL opens the tab", async function (assert) {
    await visit("/admin/plugins");

    assert.strictEqual(
      currentURL(),
      "/admin/features/advanced/plugins/settings"
    );
    assert.dom(".admin-plugins-list").exists();
  });
});
