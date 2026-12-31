import { click, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { setupPluginFeatures } from "discourse/tests/helpers/admin-ia-helpers";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

acceptance("Admin - Plugins", function (needs) {
  needs.user();

  needs.pretender((server, helper) => {
    server.get("/admin/plugins/horizontal-test-plugin.json", () =>
      helper.response({
        id: "horizontal-test-plugin",
        name: "horizontal-test-plugin",
        humanized_name: "Horizontal test plugin",
        has_settings: true,
      })
    );

    server.get("/admin/plugins/some-test-plugin.json", () =>
      helper.response({
        id: "some-test-plugin",
        name: "some-test-plugin",
        humanized_name: "Some test plugin",
        has_settings: true,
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

  test("shows plugin list and can toggle state", async function (assert) {
    await visit("/admin/plugins");

    assert
      .dom(
        "table.admin-plugins-list .admin-plugins-list__row .admin-plugins-list__name-details .admin-plugins-list__name-with-badges .admin-plugins-list__name"
      )
      .hasText("Some test plugin", "displays the plugin in the table");

    assert
      .dom(".admin-feature-tab .alert-error")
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

  test("renders horizontal FormKit rows for every plugin", async function (assert) {
    await visit("/admin/plugins/horizontal-test-plugin/settings");
    assert
      .dom('[data-setting="test_plugin_text"] .form-kit.--horizontal')
      .exists();

    await visit("/admin/plugins/some-test-plugin/settings");
    assert.true(document.title.includes(" - Plugins - Admin - "));
    assert.strictEqual(
      this.owner.lookup("service:document-title").pageTitle,
      "Some test plugin",
      "a phone's header names the plugin"
    );
    assert
      .dom('[data-setting="test_plugin_text"] .form-kit.--horizontal')
      .exists();
    assert
      .dom(".admin-site-settings-filter-controls .d-filter-controls__input")
      .exists();
  });
});

acceptance("Admin - Plugins - new navigation (spike)", function (needs) {
  needs.user({ admin: true });
  setupPluginFeatures(needs.hooks);

  needs.pretender((server, helper) => {
    const chat = {
      id: "chat",
      name: "chat",
      humanized_name: "Chat",
      authors: "Discourse",
      enabled: true,
      has_settings: true,
      admin_route: {
        location: "chat",
        label: "chat.admin.title",
        full_location: "adminPlugins.show",
        use_new_show_route: true,
      },
    };
    server.get("/admin/plugins/chat.json", () => helper.response(chat));
    server.get("/admin/plugins", () => helper.response({ plugins: [chat] }));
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

  test("a plugin's settings in its feature tab have no filter", async function (assert) {
    await visit("/admin/plugins/chat/settings");

    assert.dom(".admin-feature-item[data-feature-id='chat']").exists();
    assert.true(
      document.title.startsWith("Settings - Chat - Admin - "),
      document.title
    );
    assert.dom('[data-setting="chat_enabled"]').exists();
    assert
      .dom(".admin-site-settings-filter-controls .d-filter-controls__input")
      .doesNotExist();
  });

  test("a plugin's Settings button on the Plugins list opens its feature tab", async function (assert) {
    await visit("/admin/plugins");
    await click("[data-plugin-setting-button='chat']");

    assert.dom(".admin-feature-item[data-feature-id='chat']").exists();
    assert
      .dom(".admin-site-settings-filter-controls .d-filter-controls__input")
      .doesNotExist();
  });
});
