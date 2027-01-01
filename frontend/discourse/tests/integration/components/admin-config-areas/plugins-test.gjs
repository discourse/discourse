import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminConfigAreasPlugins from "discourse/admin/components/admin-config-areas/plugins";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import { i18n } from "discourse-i18n";

module(
  "Integration | Component | AdminConfigAreas | Plugins",
  function (hooks) {
    setupRenderingTest(hooks);

    test("lists the plugins", async function (assert) {
      const store = this.owner.lookup("service:store");
      const plugins = [
        store.createRecord("admin-plugin", {
          id: "discourse-test-plugin",
          name: "discourse-test-plugin",
          enabled: true,
        }),
      ];

      await render(
        <template><AdminConfigAreasPlugins @plugins={{plugins}} /></template>
      );

      assert.dom(".admin-plugins-list tbody tr").exists({ count: 1 });
    });

    test("says when no plugins are installed", async function (assert) {
      await render(
        <template><AdminConfigAreasPlugins @plugins={{(array)}} /></template>
      );

      assert.dom(".admin-plugins-list").doesNotExist();
      assert.dom().includesText(i18n("admin.plugins.none_installed"));
    });
  }
);
