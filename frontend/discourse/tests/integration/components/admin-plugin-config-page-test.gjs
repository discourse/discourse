import { getOwner } from "@ember/owner";
import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import AdminPluginConfigPage from "discourse/admin/components/admin-plugin-config-page";
import AdminPlugin from "discourse/admin/models/admin-plugin";
import { registerAdminPluginConfigNav } from "discourse/lib/admin-plugin-config-nav";
import { addAdminFeature } from "discourse/tests/helpers/admin-ia-helpers";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

const PLUGIN_ID = "discourse-test-plugin";

module("Integration | Component | AdminPluginConfigPage", function (hooks) {
  setupRenderingTest(hooks);

  // parity: plugins.page.nav.settings-only-hidden
  test("hides the tab nav when the plugin only has a settings tab", async function (assert) {
    const plugin = new AdminPlugin({
      id: PLUGIN_ID,
      name: PLUGIN_ID,
      humanized_name: "Test plugin",
    });
    getOwner(this).lookup("service:admin-plugin-nav-manager").currentPlugin =
      plugin;

    await render(
      <template>
        <AdminPluginConfigPage @plugin={{plugin}}>
          Test content
        </AdminPluginConfigPage>
      </template>
    );

    assert.dom(".d-nav-submenu").doesNotExist();
  });

  // parity: plugins.page.nav.multiple-tabs
  test("shows the tab nav when the plugin has more than one tab", async function (assert) {
    registerAdminPluginConfigNav(PLUGIN_ID, [
      {
        route: "adminPlugins.show.settings",
        label: "admin.plugins.change_settings_short",
      },
      {
        route: "adminPlugins.show.discourse-test-plugin.one",
        label: "admin.title",
      },
    ]);
    const plugin = new AdminPlugin({
      id: PLUGIN_ID,
      name: PLUGIN_ID,
      humanized_name: "Test plugin",
    });
    getOwner(this).lookup("service:admin-plugin-nav-manager").currentPlugin =
      plugin;

    await render(
      <template>
        <AdminPluginConfigPage @plugin={{plugin}}>
          Test content
        </AdminPluginConfigPage>
      </template>
    );

    assert.dom(".admin-plugin-config-page__top-nav-item").exists({ count: 2 });
  });

  // parity: plugins.page.tabs-for-plugin
  test("renders tabs for @plugin when the nav manager has moved on to another plugin", async function (assert) {
    registerAdminPluginConfigNav("discourse-other-plugin", [
      {
        route: "adminPlugins.show.discourse-other-plugin.one",
        label: "admin.title",
      },
      {
        route: "adminPlugins.show.discourse-other-plugin.two",
        label: "admin.back_to_forum",
      },
    ]);
    const plugin = new AdminPlugin({
      id: PLUGIN_ID,
      name: PLUGIN_ID,
      humanized_name: "Test plugin",
    });
    getOwner(this).lookup("service:admin-plugin-nav-manager").currentPlugin =
      new AdminPlugin({
        id: "discourse-other-plugin",
        name: "discourse-other-plugin",
      });

    await render(
      <template>
        <AdminPluginConfigPage @plugin={{plugin}}>
          Test content
        </AdminPluginConfigPage>
      </template>
    );

    assert.dom(".d-nav-submenu").doesNotExist();
  });

  // parity: plugins.page.tabs-link-plugin
  test("links tabs to @plugin explicitly", async function (assert) {
    registerAdminPluginConfigNav(PLUGIN_ID, [
      {
        route: "adminPlugins.show.settings",
        label: "admin.plugins.change_settings_short",
      },
      {
        route: "adminPlugins.show.discourse-test-plugin.one",
        label: "admin.title",
      },
    ]);
    const plugin = new AdminPlugin({
      id: PLUGIN_ID,
      name: PLUGIN_ID,
      humanized_name: "Test plugin",
    });
    getOwner(this).lookup("service:admin-plugin-nav-manager").currentPlugin =
      plugin;

    await render(
      <template>
        <AdminPluginConfigPage @plugin={{plugin}}>
          Test content
        </AdminPluginConfigPage>
      </template>
    );

    assert
      .dom(".admin-plugin-config-page__top-nav-item a")
      .hasAttribute("href", `/admin/plugins/${PLUGIN_ID}/settings`);
  });

  test("renders in the feature's header when a feature tab opens it", async function (assert) {
    this.currentUser.admin = true;
    this.siteSettings.admin_new_navigation = true;
    registerAdminPluginConfigNav(PLUGIN_ID, [
      { route: "adminPlugins.show.settings", label: "admin.title" },
      {
        route: "adminPlugins.show.discourse-test-plugin.one",
        label: "admin.title",
      },
    ]);
    addAdminFeature({
      section: "spaces",
      item: { id: "test-feature", name: "Test feature", icon: "plug" },
      tabs: [
        {
          id: "one",
          name: "One",
          route: "adminPlugins.show.discourse-test-plugin.one",
          routeModels: [PLUGIN_ID],
          href: `/admin/plugins/${PLUGIN_ID}/one`,
        },
        { id: "settings", name: "Settings", settings: ["title"] },
      ],
    });
    sinon
      .stub(getOwner(this).lookup("service:router"), "currentRoute")
      .get(() => ({
        name: "adminPlugins.show.discourse-test-plugin.one",
        params: {},
        parent: { name: "adminPlugins.show", params: { plugin_id: PLUGIN_ID } },
      }));
    const plugin = new AdminPlugin({
      id: PLUGIN_ID,
      name: PLUGIN_ID,
      humanized_name: "Test plugin",
    });

    await render(
      <template>
        <AdminPluginConfigPage @plugin={{plugin}}>
          Test content
        </AdminPluginConfigPage>
      </template>
    );

    assert.dom(".d-page-header").exists({ count: 1 });
    assert
      .dom(
        ".admin-feature-item[data-feature-id='test-feature'] .d-page-header__title"
      )
      .hasText("Test feature");
    assert.dom(".admin-feature-item__tab").exists({ count: 2 });
    assert.dom(".admin-plugin-config-page__top-nav-item").doesNotExist();
    assert.dom(".admin-plugin-config-area").hasText("Test content");
    assert
      .dom(
        ".admin-feature-tab > .admin-feature-tab__page-embed.--own-page .admin-plugin-config-area"
      )
      .exists("embedded like core tabs' pages");
  });

  test("its settings page marks the feature's Settings tab", async function (assert) {
    this.currentUser.admin = true;
    this.siteSettings.admin_new_navigation = true;
    addAdminFeature({
      section: "spaces",
      item: {
        id: "test-feature",
        name: "Test feature",
        icon: "plug",
        plugin: PLUGIN_ID,
      },
      tabs: [
        { id: "one", name: "One", href: "/one" },
        { id: "settings", name: "Settings", settings: ["title"] },
      ],
    });
    sinon
      .stub(getOwner(this).lookup("service:router"), "currentRoute")
      .get(() => ({
        name: "adminPlugins.show.settings",
        params: {},
        parent: { name: "adminPlugins.show", params: { plugin_id: PLUGIN_ID } },
      }));
    pretender.get("/admin/config/site_settings.json", () =>
      response({
        site_settings: [
          {
            setting: "title",
            description: "title description",
            default: "",
            value: "",
            type: "string",
            category: "required",
          },
        ],
      })
    );
    const plugin = new AdminPlugin({ id: PLUGIN_ID, name: PLUGIN_ID });

    await render(
      <template>
        <AdminPluginConfigPage @plugin={{plugin}}>
          Today's settings list
        </AdminPluginConfigPage>
      </template>
    );

    assert
      .dom(".admin-feature-item__tab[data-tab-id='settings'] a")
      .hasClass("active");
    assert
      .dom(".admin-feature-tab[data-tab-id='settings']")
      .exists("shows the feature's Settings tab");
    assert.dom("[data-name='title'], [data-setting='title']").exists();
    assert
      .dom(".admin-plugin-config-area")
      .doesNotExist("not today's list of every plugin setting");
  });

  test("keeps its own header while the new admin navigation is off", async function (assert) {
    this.currentUser.admin = true;
    addAdminFeature({
      section: "spaces",
      item: {
        id: "test-feature",
        name: "Test feature",
        icon: "plug",
        plugin: PLUGIN_ID,
      },
      tabs: [{ id: "settings", name: "Settings", settings: ["title"] }],
    });
    sinon
      .stub(getOwner(this).lookup("service:router"), "currentRoute")
      .get(() => ({
        name: "adminPlugins.show.settings",
        params: {},
        parent: { name: "adminPlugins.show", params: { plugin_id: PLUGIN_ID } },
      }));
    const plugin = new AdminPlugin({
      id: PLUGIN_ID,
      name: PLUGIN_ID,
      humanized_name: "Test plugin",
    });

    await render(
      <template><AdminPluginConfigPage @plugin={{plugin}} /></template>
    );

    assert.dom(".admin-feature-item").doesNotExist();
    assert.dom(".admin-feature-tab").doesNotExist();
    assert.dom(".d-page-header__title").hasText("Test plugin");
  });
});
