import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminHome from "discourse/admin/components/admin-home";
import { setupPluginFeatures } from "discourse/tests/helpers/admin-ia-helpers";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { i18n } from "discourse-i18n";

module("Integration | Component | AdminHome", function (hooks) {
  setupRenderingTest(hooks);
  setupPluginFeatures(hooks);

  hooks.beforeEach(function () {
    pretender.get("/admin/config/site_settings.json", () =>
      response({ site_settings: [] })
    );
  });

  test("Explore shows the server's suggestions first", async function (assert) {
    pretender.get("/admin/features/explore.json", () =>
      response({ suggestions: [{ kind: "review_backlog", count: 3 }] })
    );

    await render(<template><AdminHome /></template>);

    assert
      .dom("[data-group='explore'] .admin-feature-tile")
      .includesText(
        i18n("admin.new_navigation.explore.review_backlog.title", { count: 3 })
      );
  });

  test("Explore still suggests new features when suggestions fail", async function (assert) {
    pretender.get("/admin/features/explore.json", () => response(500, {}));

    await render(<template><AdminHome /></template>);

    assert.dom("[data-group='explore'] .admin-feature-tile").exists();
  });

  test("shows up to six recent pages and no Favorites", async function (assert) {
    pretender.get("/admin/features/explore.json", () =>
      response({ suggestions: [] })
    );
    this.owner.lookup("service:admin-features-history").visits = [
      1, 2, 3, 4, 5, 6, 7,
    ].map((n) => ({
      url: `/admin/page-${n}`,
      title: `Page ${n}`,
      icon: "gear",
      at: Date.now(),
    }));
    this.owner.lookup("service:admin-features-favorites").pages = [
      { url: "/admin/fav", title: "Fav", icon: "star" },
    ];

    await render(<template><AdminHome /></template>);

    assert
      .dom("[data-group='recent'] .admin-feature-tile")
      .exists({ count: 6 });
    assert.dom("[data-group='favorites']").doesNotExist();
  });
});
