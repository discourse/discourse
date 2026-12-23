import { currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { withPluginApi } from "discourse/lib/plugin-api";
import {
  addAdminFeature,
  adminFeatureUrl,
} from "discourse/tests/helpers/admin-ia-helpers";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

const PluginActions = <template>
  <@actions.Primary class="test-plugin-action" @translatedLabel="Export" />
</template>;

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
        adminFeatures: { redirects: [] },
        adminTabSettings: {},
      })
    );
    server.get("/admin/config/site_settings.json", () =>
      helper.response({ site_settings: [] })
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

  test("a plugin's header actions are on its feature's tabs", async function (assert) {
    withPluginApi((api) =>
      api.registerPluginHeaderActionComponent("test-plugin", PluginActions)
    );
    addAdminFeature({
      section: "community",
      item: { id: "polls", name: "Polls", icon: "gear" },
      tabs: [{ id: "settings", name: "Settings", settings: ["title"] }],
    });

    await visit(adminFeatureUrl("polls", "settings"));

    assert.dom(".admin-feature-tab[data-tab-id='settings']").exists();
    assert.dom(".test-plugin-action").exists({ count: 1 });
  });
});
