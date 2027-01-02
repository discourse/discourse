import { click, currentURL, findAll, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { AUTO_GROUPS } from "discourse/lib/constants";
import { withPluginApi } from "discourse/lib/plugin-api";
import PreloadStore from "discourse/lib/preload-store";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

// A plugin with an admin page, settings and tabs of its own, that places
// nothing in the admin navigation.
const UNPLACED = {
  id: "unplaced-plugin",
  name: "unplaced-plugin",
  humanized_name: "Unplaced plugin",
  authors: "A third party",
  enabled: true,
  has_settings: true,
  admin_route: {
    location: "unplaced-plugin",
    label: "admin.plugins.title",
    full_location: "adminPlugins.show",
    use_new_show_route: true,
  },
};

acceptance(
  "Admin - new navigation - a plugin that places nothing",
  function (needs) {
    needs.user({ admin: true, visibleGroups: [AUTO_GROUPS.admins] });
    needs.settings({ navigation_menu: "sidebar" });
    needs.hooks.beforeEach(() => {
      PreloadStore.store("visiblePlugins", [UNPLACED]);
      withPluginApi((api) => {
        api.addAdminPluginConfigurationNav(UNPLACED.name, [
          { text: "Overview", route: "adminPlugins.show" },
        ]);
        api.addAdminSidebarSectionLink("root", {
          name: "unplaced_page",
          text: "Unplaced page",
          href: "/admin/unplaced-page",
        });
      });
    });
    needs.pretender((server, helper) => {
      server.get("/admin/plugins", () =>
        helper.response({ plugins: [UNPLACED] })
      );
      server.get(`/admin/plugins/${UNPLACED.name}.json`, () =>
        helper.response(UNPLACED)
      );
      server.get("/admin/config/site_settings.json", () =>
        helper.response({
          site_settings: [
            {
              setting: "unplaced_plugin_enabled",
              description: "Enable the unplaced plugin",
              type: "bool",
              value: "true",
              default: "true",
              category: "plugins",
              plugin: UNPLACED.name,
            },
          ],
        })
      );
    });

    test("the sidebar has no Other section and no link to its pages", async function (assert) {
      await visit("/admin");

      assert
        .dom(".sidebar-section[data-section-name='admin-other']")
        .doesNotExist();
      const texts = findAll(".sidebar-section-link").map((link) =>
        link.textContent.trim()
      );
      assert.false(texts.includes("Unplaced plugin"), "no plugin page link");
      assert.false(texts.includes("Unplaced page"), "no link the plugin added");
    });

    test("its Settings button on the Plugins list opens its settings page", async function (assert) {
      await visit("/admin/plugins");
      await click(`[data-plugin-setting-button='${UNPLACED.name}']`);

      assert.strictEqual(
        currentURL(),
        `/admin/plugins/${UNPLACED.name}/settings`
      );
      assert.deepEqual(
        findAll(".d-breadcrumbs__item").map((crumb) =>
          crumb.textContent.trim()
        ),
        [
          i18n("admin_title"),
          i18n("admin.plugins.title"),
          "Unplaced plugin",
          i18n("settings"),
        ]
      );
      assert
        .dom(".admin-plugin-config-page__top-nav-item")
        .exists({ count: 2 }, "keeps the tabs the plugin registers");
      assert.dom('[data-setting="unplaced_plugin_enabled"]').exists();
      assert
        .dom(".admin-site-settings-filter-controls .d-filter-controls__input")
        .exists();
    });
  }
);
