import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminHome from "discourse/admin/components/admin-home";
import { withPluginApi } from "discourse/lib/plugin-api";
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
      response({ suggestions: [{ kind: "setup_wizard" }] })
    );

    await render(<template><AdminHome /></template>);

    assert
      .dom("[data-group='explore'] .admin-feature-tile")
      .includesText(i18n("admin.new_navigation.explore.setup_wizard.title"));
    assert.dom(".admin-home__health").doesNotExist("nothing needs attention");
  });

  test("shows problems and items waiting in Review", async function (assert) {
    pretender.get("/admin/features/explore.json", () =>
      response({ suggestions: [], health: { problems: 2, review: 1 } })
    );

    await render(<template><AdminHome /></template>);

    assert
      .dom("[data-health='problems']")
      .hasText(i18n("admin.new_navigation.home.problems", { count: 2 }))
      .hasAttribute("href", "/admin/features/advanced/problem-checks");
    assert
      .dom("[data-health='review']")
      .hasText(i18n("admin.new_navigation.home.review", { count: 1 }))
      .hasAttribute("href", "/review");
  });

  test("passes the version check to the update notice outlet", async function (assert) {
    withPluginApi((api) =>
      api.renderInOutlet(
        "admin-upgrade-header",
        <template>
          <span class="test-update-notice">
            {{@outletArgs.versionCheck.latest_version}}
          </span>
        </template>
      )
    );
    pretender.get("/admin/features/explore.json", () =>
      response({ suggestions: [], version: { latest_version: "2026.12.0" } })
    );

    await render(<template><AdminHome /></template>);

    assert.dom(".test-update-notice").hasText("2026.12.0");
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
    assert
      .dom("[data-group='recent'] .admin-feature-tile__meta")
      .exists({ count: 6 }, "says when each was visited");
    assert.dom("[data-group='favorites']").doesNotExist();
  });

  test("says when a recent page was visited in plain text", async function (assert) {
    pretender.get("/admin/features/explore.json", () =>
      response({ suggestions: [] })
    );
    this.owner.lookup("service:admin-features-history").visits = [
      { url: "/admin/page", title: "Page", icon: "gear", at: Date.now() },
    ];

    await render(<template><AdminHome /></template>);

    assert
      .dom("[data-group='recent'] .admin-feature-tile__meta")
      .hasText(i18n("now"));
  });
});
