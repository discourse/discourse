import { click, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { addAdminFeature } from "discourse/tests/helpers/admin-ia-helpers";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

function breadcrumbLabels() {
  return [...document.querySelectorAll(".d-breadcrumbs__item")].map((item) =>
    item.textContent.trim()
  );
}

acceptance("Admin - Plugins", function (needs) {
  needs.user();

  needs.pretender((server, helper) => {
    server.get("/admin/plugins/horizontal-test-plugin.json", () =>
      helper.response({
        id: "horizontal-test-plugin",
        name: "horizontal-test-plugin",
        humanized_name: "Horizontal test plugin",
        has_settings: true,
        use_horizontal_settings_form: true,
      })
    );

    server.get("/admin/plugins/some-test-plugin.json", () =>
      helper.response({
        id: "some-test-plugin",
        name: "some-test-plugin",
        humanized_name: "Some test plugin",
        has_settings: true,
        use_horizontal_settings_form: false,
      })
    );

    server.get("/admin/config/site_settings.json", () =>
      helper.response({
        site_settings: [
          {
            setting: "test_plugin_text",
            description: "A text setting",
            type: "string",
            value: "Default text",
            default: "Default text",
            category: "plugins",
          },
        ],
      })
    );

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
            admin_route: {
              location: "testlocation",
              label: "test.plugin.label",
              full_location: "adminPlugins.testlocation",
            },
            enabled: true,
            enabled_setting: "testplugin_enabled",
            has_settings: true,
            is_official: true,
            commit_hash: "1234567890abcdef",
            commit_url:
              "https://github.com/username/some-test-plugin/commit/1234567890abcdef",
          },
        ],
      })
    );

    server.put("/admin/site_settings/testplugin_enabled", () =>
      helper.response(200, {})
    );
  });

  // parity: plugins.list.howto-link
  test("links to how to install plugins", async function (assert) {
    await visit("/admin/plugins");

    assert
      .dom(".admin-plugins-howto")
      .hasAttribute(
        "href",
        "https://meta.discourse.org/t/install-a-plugin/19157"
      );
  });

  // parity: plugins.list
  // parity: plugins.toggle
  test("shows plugin list and can toggle state", async function (assert) {
    await visit("/admin/plugins");

    assert
      .dom(
        "table.admin-plugins-list .admin-plugins-list__row .admin-plugins-list__name-details .admin-plugins-list__name-with-badges .admin-plugins-list__name"
      )
      .hasText("Some test plugin", "displays the plugin in the table");

    assert
      .dom(".admin-plugins .admin-config-page .alert-error")
      .exists("shows an error for unknown routes");

    assert
      .dom(
        "table.admin-plugins-list tr .admin-plugins-list__version a.commit-hash"
      )
      .hasAttribute(
        "href",
        "https://github.com/username/some-test-plugin/commit/1234567890abcdef",
        "displays a commit hash with a link to commit url"
      );

    const toggleSelector =
      "table.admin-plugins-list tr .admin-plugins-list__enabled button";
    assert
      .dom(toggleSelector)
      .hasAria("checked", "true", "displays the plugin as enabled");

    await click(toggleSelector);
    assert
      .dom(toggleSelector)
      .hasAria("checked", "false", "displays the plugin as enabled");
  });

  // parity: plugins.show.settings.horizontal
  test("renders horizontal FormKit rows for a plugin that opts in", async function (assert) {
    await visit("/admin/plugins/horizontal-test-plugin/settings");

    assert
      .dom('[data-setting="test_plugin_text"] .form-kit.--horizontal')
      .exists("renders the setting in a horizontal FormKit row");
  });

  // parity: plugins.show.settings
  test("a plugin's settings page has the plugin's breadcrumbs", async function (assert) {
    await visit("/admin/plugins/some-test-plugin/settings");

    assert.deepEqual(breadcrumbLabels(), [
      "Admin",
      "Plugins",
      "Some test plugin",
      "Settings",
    ]);
  });

  test("renders the standard layout for a plugin using the default", async function (assert) {
    await visit("/admin/plugins/some-test-plugin/settings");

    assert
      .dom('[data-setting="test_plugin_text"] .setting-label')
      .exists("renders the setting in the standard layout");
  });

  // parity: plugins.show.settings.breadcrumbs
  test("a plugin's settings page sits under Admin › Plugins › plugin name", async function (assert) {
    await visit("/admin/plugins/some-test-plugin/settings");

    assert.deepEqual(
      [...document.querySelectorAll(".d-breadcrumbs__item")].map((item) =>
        item.textContent.trim()
      ),
      ["Admin", "Plugins", "Some test plugin", "Settings"]
    );
  });
});

acceptance("Admin - Plugins - new navigation", function (needs) {
  needs.user({ admin: true });
  needs.settings({ admin_new_navigation: true });

  needs.hooks.beforeEach(() =>
    addAdminFeature({
      section: "spaces",
      after: "discussion",
      item: {
        id: "chat",
        name: "Chat",
        icon: "comment",
        plugin: "chat",
        toggleSetting: "chat_enabled",
      },
      tabs: [{ id: "settings", name: "Settings", settings: ["chat_enabled"] }],
    })
  );

  needs.pretender((server, helper) => {
    server.get("/admin/features/registry.json", () =>
      helper.response({
        adminFeatures: { redirects: [] },
        adminTabSettings: {},
      })
    );
    server.get("/admin/plugins/chat.json", () =>
      helper.response({
        id: "chat",
        name: "chat",
        humanized_name: "Chat",
        has_settings: true,
      })
    );
    server.get("/admin/config/site_settings.json", () =>
      helper.response({
        site_settings: [
          {
            setting: "chat_enabled",
            description: "Enable chat",
            type: "bool",
            value: "true",
            default: "true",
            category: "plugins",
          },
        ],
      })
    );
  });

  test("a plugin's settings open in its feature, without a filter", async function (assert) {
    await visit("/admin/plugins/chat/settings");

    assert.dom(".admin-feature-item[data-feature-id='chat']").exists();
    assert.dom(".admin-feature-item .d-page-header__title").hasText("Chat");
    assert.dom('[data-setting="chat_enabled"]').exists();
    assert.dom(".admin-site-settings-filter-controls__input").doesNotExist();
  });

  test("a plugin page in a feature has the feature's breadcrumbs once", async function (assert) {
    await visit("/admin/plugins/chat/settings");

    // As on the feature's Settings tab, which the page shows.
    assert.deepEqual(breadcrumbLabels(), [
      "Admin",
      "Community",
      "Spaces",
      "Chat",
    ]);
  });
});

acceptance("Admin - Plugins - settings of two plugins", function (needs) {
  needs.user();

  needs.pretender((server, helper) => {
    ["alpha", "beta"].forEach((name) => {
      server.get(`/admin/plugins/${name}-plugin.json`, () =>
        helper.response({
          id: `${name}-plugin`,
          name: `${name}-plugin`,
          humanized_name: `${name} plugin`,
          has_settings: true,
        })
      );
    });

    server.get("/admin/config/site_settings.json", (request) => {
      const prefix = request.queryParams.plugin.replace("-plugin", "");
      return helper.response({
        site_settings: [
          {
            setting: `${prefix}_text`,
            description: "A text setting",
            type: "string",
            value: "",
            default: "",
            category: "plugins",
          },
        ],
      });
    });
  });

  // parity: plugins.show.settings.switch-plugin
  test("going from one plugin's settings to another's shows the second plugin's settings", async function (assert) {
    await visit("/admin/plugins/alpha-plugin/settings");
    assert.dom('[data-setting="alpha_text"]').exists();

    await visit("/admin/plugins/beta-plugin/settings");
    assert.dom('[data-setting="beta_text"]').exists();
    assert.dom('[data-setting="alpha_text"]').doesNotExist();
  });
});
