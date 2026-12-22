import { render, select } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeaturePlugins from "discourse/admin/components/admin-feature-plugins";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { i18n } from "discourse-i18n";

module("Integration | Component | AdminFeaturePlugins", function (hooks) {
  setupRenderingTest(hooks);

  test("lists today's installed plugins", async function (assert) {
    pretender.get("/admin/plugins", () =>
      response({
        plugins: [
          { id: "chat", name: "chat", enabled: true, is_official: true },
          { id: "poll", name: "poll", enabled: false, is_official: true },
        ],
      })
    );

    await render(<template><AdminFeaturePlugins /></template>);

    assert.dom(".admin-plugins-list .d-table__body tr").exists({ count: 2 });
    assert.dom(".alert-error").doesNotExist();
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
    pretender.get("/admin/plugins", () => response({ plugins: [] }));

    await render(<template><AdminFeaturePlugins /></template>);

    assert.dom().includesText(i18n("admin.plugins.none_installed"));
  });

  test("links to how to install plugins", async function (assert) {
    pretender.get("/admin/plugins", () => response({ plugins: [] }));

    await render(<template><AdminFeaturePlugins /></template>);

    assert
      .dom(".admin-feature-plugins__howto a")
      .hasAttribute(
        "href",
        "https://meta.discourse.org/t/install-a-plugin/19157"
      )
      .hasText(i18n("admin.plugins.howto"));
  });

  test("warns about an enabled plugin's admin page that doesn't load", async function (assert) {
    pretender.get("/admin/plugins", () =>
      response({
        plugins: [
          {
            id: "broken",
            name: "broken",
            enabled: true,
            admin_route: {
              label: "broken.title",
              location: "broken",
              use_new_show_route: false,
            },
          },
        ],
      })
    );

    await render(<template><AdminFeaturePlugins /></template>);

    assert
      .dom(".alert-error")
      .hasText(
        i18n("admin.plugins.broken_route", { name: i18n("broken.title") })
      );
  });
});
