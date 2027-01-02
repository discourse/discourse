import { render, select, waitFor } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeaturePlugins from "discourse/admin/components/admin-feature-plugins";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { i18n } from "discourse-i18n";

module("Integration | Component | AdminFeaturePlugins", function (hooks) {
  setupRenderingTest(hooks);

  test("lists today's installed plugins in the tab", async function (assert) {
    pretender.get("/admin/plugins", () =>
      response({
        plugins: [
          { id: "chat", name: "chat", enabled: true },
          { id: "poll", name: "poll", enabled: false },
        ],
      })
    );

    await render(<template><AdminFeaturePlugins /></template>);
    await waitFor(".admin-plugins-list");

    assert.dom(".admin-plugins-list .d-table__body tr").exists({ count: 2 });
  });

  // parity: plugins.list.filter.status
  test("filters the list by enabled and disabled", async function (assert) {
    pretender.get("/admin/plugins", () =>
      response({
        plugins: [
          { id: "chat", name: "chat", enabled: true },
          { id: "poll", name: "poll", enabled: false },
        ],
      })
    );
    await render(<template><AdminFeaturePlugins /></template>);

    for (const [status, name] of [
      ["disabled", "poll"],
      ["enabled", "chat"],
    ]) {
      await select(".d-filter-controls__dropdown", status);
      assert.dom(".admin-plugins-list__row").exists({ count: 1 });
      assert.dom(`[data-plugin-name='${name}']`).exists();
    }
  });

  test("says so when no plugins are installed", async function (assert) {
    await render(<template><AdminFeaturePlugins /></template>);

    assert.dom().includesText(i18n("admin.plugins.none_installed"));
  });
});
