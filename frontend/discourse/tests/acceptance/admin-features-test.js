import { click, currentURL, fillIn, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { ADMIN_IA_SECTIONS } from "discourse/admin/lib/admin-ia";
import { withPluginApi } from "discourse/lib/plugin-api";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

function featureData(needs) {
  needs.pretender((server, helper) => {
    server.get("/admin/features/registry.json", () =>
      helper.response({
        adminFeatures: { features: [], tabs: [], redirects: [] },
        adminTabSettings: {},
      })
    );
    server.get("/admin/config/site_settings.json", () =>
      helper.response({
        site_settings: [
          { setting: "enable_badges", value: true, type: "bool" },
        ],
      })
    );
  });
}

acceptance("Admin - features, new navigation off", function (needs) {
  needs.user({ admin: true });
  featureData(needs);

  test("the feature pages are not found", async function (assert) {
    await visit("/admin/features/appearance/branding/logo");

    assert.dom(".admin-features").doesNotExist();
    assert.dom(".admin-feature-item").doesNotExist();
    assert.dom(".error-page").exists();
    assert.strictEqual(
      currentURL(),
      "/admin/features/appearance/branding/logo",
      "keeps the URL"
    );
  });
});

acceptance("Admin - features, new navigation on", function (needs) {
  needs.user({ admin: true });
  needs.settings({ admin_new_navigation: true });
  featureData(needs);

  test("All features lists the sections and can be filtered", async function (assert) {
    await visit("/admin/features");

    assert.true(document.title.startsWith("All features - "));
    assert.dom(".admin-features__section").exists();

    await fillIn(".admin-features__filter", "watched words");

    assert.dom(".admin-feature-card").exists({ count: 1 });
    assert.dom(".admin-feature-card[data-feature-id='watched-words']").exists();
  });

  test("a section page lists its features", async function (assert) {
    await visit("/admin/features/moderation");

    assert.dom(".d-page-header__title").hasText("Moderation");
    assert.dom(".admin-feature-card[data-feature-id='trust-levels']").exists();
  });

  test("a feature with an enabling setting can be switched on and off", async function (assert) {
    await visit("/admin/features/members");

    assert
      .dom(
        ".admin-feature-card[data-feature-id='badges'] .admin-feature-toggle[data-setting='enable_badges']"
      )
      .exists();
    assert
      .dom(".admin-feature-card[data-feature-id='users'] .admin-feature-toggle")
      .doesNotExist();

    await visit("/admin/features/members/badges/settings");

    assert
      .dom(".d-page-header .admin-feature-toggle[data-setting='enable_badges']")
      .exists();
  });

  test("a feature opens on its first tab, with its other tabs", async function (assert) {
    await visit("/admin/features/appearance");
    await click(
      ".admin-feature-card[data-feature-id='branding'] .admin-feature-card__link"
    );

    assert.strictEqual(
      currentURL(),
      "/admin/features/appearance/branding/logo"
    );
    assert.dom(".d-page-header__title").hasText("Branding");
    assert.dom(".admin-feature-item__tab").exists({ count: 3 });
    assert.dom(".admin-feature-tab[data-tab-id='logo']").exists();

    await click(".admin-feature-item__tab[data-tab-id='fonts'] a");

    assert.strictEqual(
      currentURL(),
      "/admin/features/appearance/branding/fonts"
    );
    assert.true(document.title.startsWith("Fonts - Branding - "));
  });

  test("a feature's breadcrumbs name its section", async function (assert) {
    await visit("/admin/features/appearance/branding/fonts");

    assert.dom(".d-breadcrumbs__item").exists({ count: 3 });
    assert
      .dom(".d-breadcrumbs__item:nth-child(2) a")
      .hasAttribute("href", "/admin/features/appearance");
  });

  test("core tabs open loaded routes, except pages not built yet", async function (assert) {
    await visit("/admin/features");
    const router = this.owner.lookup("service:router");

    const missing = ADMIN_IA_SECTIONS.flatMap((section) =>
      section.items.flatMap((item) =>
        (item.tabs ?? [])
          .filter((tab) => tab.route)
          .filter((tab) => {
            try {
              router.urlFor(tab.route, ...(tab.routeModels ?? []));
              return false;
            } catch {
              return true;
            }
          })
          .map((tab) => `${item.id}/${tab.id}`)
      )
    );

    assert.deepEqual(missing, [
      "dashboard/highlights",
      "all-settings/settings",
    ]);
    assert
      .dom(".admin-feature-card[data-feature-id='dashboard']")
      .doesNotExist();
    assert.dom(".admin-feature-card[data-feature-id='reports']").exists();
  });

  test("an unknown feature goes back to All features", async function (assert) {
    await visit("/admin/features/appearance/nothing-here");

    assert.strictEqual(currentURL(), "/admin/features");
  });

  test("plugins can add a feature to a section", async function (assert) {
    withPluginApi((api) =>
      api.addAdminFeature({
        section: "spaces",
        item: { id: "polls", name: "Polls", icon: "chart-bar" },
        tabs: [
          { id: "settings", name: "Settings", settings: ["poll_enabled"] },
        ],
      })
    );

    await visit("/admin/features/spaces");
    await click(
      ".admin-feature-card[data-feature-id='polls'] .admin-feature-card__link"
    );

    assert.strictEqual(currentURL(), "/admin/features/spaces/polls/settings");
    assert.dom(".d-page-header__title").hasText("Polls");
  });
});

acceptance("Admin - features, new navigation on, moderator", function (needs) {
  needs.user({ admin: false, moderator: true });
  needs.settings({ admin_new_navigation: true });
  featureData(needs);

  test("shows only what moderators can use", async function (assert) {
    await visit("/admin/features/members");

    assert.dom(".admin-feature-card").exists({ count: 2 }, "Users and Groups");
    assert
      .dom(
        ".admin-feature-card[data-feature-id='users'] .admin-feature-card__link"
      )
      .hasAttribute(
        "href",
        "/admin/users/list/active",
        "the first tab is today's list"
      );
  });

  test("admin-only features send moderators back", async function (assert) {
    await visit("/admin/features/appearance/branding");

    assert.strictEqual(currentURL(), "/admin/features");
  });
});
