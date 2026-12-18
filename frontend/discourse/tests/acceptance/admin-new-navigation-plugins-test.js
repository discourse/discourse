import { click, find, findAll, visit } from "@ember/test-helpers";
import { test } from "qunit";
import sinon from "sinon";
import { AUTO_GROUPS } from "discourse/lib/constants";
import { withPluginApi } from "discourse/lib/plugin-api";
import PreloadStore from "discourse/lib/preload-store";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import I18n from "discourse-i18n";

const OTHER = ".sidebar-section[data-section-name='admin-other']";

const plugin = (name, humanizedName) => ({
  name,
  humanized_name: humanizedName,
  enabled: true,
  admin_route: {
    location: name,
    full_location: "adminPlugins.show",
    use_new_show_route: true,
  },
});

async function openOther() {
  await visit("/admin");
  if (find(`${OTHER} .sidebar-section-header[aria-expanded='false']`)) {
    await click(`${OTHER} .sidebar-section-header`);
  }
}

acceptance("Admin - new navigation - plugin pages", function (needs) {
  needs.user({ admin: true, visibleGroups: [AUTO_GROUPS.admins] });
  needs.settings({ navigation_menu: "sidebar" });
  needs.hooks.beforeEach(() => {
    PreloadStore.store("visiblePlugins", [
      plugin("zebra-plugin", "Zebra plugin"),
      plugin("banana-plugin", "Discourse Banana plugin"),
      plugin("apple-plugin", "Apple plugin"),
      plugin("monkey-plugin", "Monkey plugin"),
    ]);
  });

  // parity: sidebar.plugins.links-sorted
  test("Other lists plugin pages alphabetically, without the Discourse prefix", async function (assert) {
    await openOther();

    const texts = findAll(
      `${OTHER} .sidebar-section-link[data-link-name^='admin_plugin_'] .sidebar-section-link-content-text`
    ).map((element) => element.textContent.trim());

    assert.deepEqual(texts, [
      "Apple plugin",
      "Banana plugin",
      "Monkey plugin",
      "Zebra plugin",
    ]);
  });

  // parity: sidebar.plugin-icon
  test("a plugin's icon can be set through the plugin API", async function (assert) {
    withPluginApi((api) => api.setAdminPluginIcon("apple-plugin", "rocket"));

    await openOther();

    assert
      .dom(
        `${OTHER} .sidebar-section-link[data-link-name='admin_plugin_apple-plugin'] .d-icon-rocket`
      )
      .exists();
  });

  // parity: sidebar.plugin-icon.default
  test("plugins get the gear by default, and a falsy icon is ignored", async function (assert) {
    const warn = sinon.stub(console, "warn");
    withPluginApi((api) => api.setAdminPluginIcon("apple-plugin", ""));
    assert.true(warn.calledWith("", "An icon must be provided!"));
    warn.restore();

    await openOther();

    assert
      .dom(
        `${OTHER} .sidebar-section-link[data-link-name='admin_plugin_apple-plugin'] .d-icon-gear`
      )
      .exists();
    assert
      .dom(
        `${OTHER} .sidebar-section-link[data-link-name='admin_plugin_zebra-plugin'] .d-icon-gear`
      )
      .exists();
  });
});

let locale;
acceptance(
  "Admin - new navigation - untranslated plugin links",
  function (needs) {
    needs.user({ admin: true, visibleGroups: [AUTO_GROUPS.admins] });
    needs.settings({ navigation_menu: "sidebar" });
    needs.hooks.beforeEach(() => {
      locale = I18n.locale;
      I18n.locale = "fr_FOO";
      withPluginApi((api) =>
        api.addAdminSidebarSectionLink("root", {
          name: "test_section_link",
          label: "admin.plugins.title",
          href: "/some-plugin-page",
          icon: "gear",
        })
      );
    });
    needs.hooks.afterEach(() => {
      I18n.locale = locale;
    });

    // parity: sidebar.plugin-api.untranslated-fallback
    test("a link whose label isn't translated yet still shows, through the I18n fallback", async function (assert) {
      await openOther();

      assert
        .dom(
          `${OTHER} .sidebar-section-link[data-link-name='admin_additional_root_test_section_link']`
        )
        .exists();
    });
  }
);
