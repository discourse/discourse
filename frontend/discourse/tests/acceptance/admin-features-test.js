import { click, currentURL, fillIn, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { ADMIN_IA_SECTIONS } from "discourse/admin/lib/admin-ia";
import { withPluginApi } from "discourse/lib/plugin-api";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

function breadcrumbLabels() {
  return [...document.querySelectorAll(".d-breadcrumbs__item")].map((item) =>
    item.textContent.trim()
  );
}

function colorPalettes(server, helper) {
  server.get("/admin/config/colors", () =>
    helper.response({ palettes: [], extras: {} })
  );
}

function featureData(needs) {
  needs.pretender((server, helper) => {
    colorPalettes(server, helper);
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
  const permalinkPaths = [];

  needs.user({ admin: true });
  needs.hooks.beforeEach(() => (permalinkPaths.length = 0));
  needs.pretender((server, helper) => {
    colorPalettes(server, helper);
    server.get("/permalink-check.json", (request) => {
      permalinkPaths.push(request.queryParams.path);

      if (request.queryParams.path === "/admin/features/moved") {
        return helper.response({
          found: true,
          internal: true,
          target_url: "/faq",
        });
      }

      return helper.response({
        found: false,
        html: "<div class='page-not-found'>not found</div>",
      });
    });
  });

  test("today's pages keep their own breadcrumbs", async function (assert) {
    await visit("/admin/config/colors");

    assert.deepEqual(breadcrumbLabels(), [
      "Admin",
      i18n("admin.config.color_palettes.title"),
    ]);

    await visit("/admin/customize/watched_words/action/block");

    assert.deepEqual(breadcrumbLabels(), [
      "Admin",
      i18n("admin.config.watched_words.title"),
    ]);
  });

  test("a feature page URL is handled like any unknown admin URL", async function (assert) {
    await visit("/admin/no-such-page");

    assert.dom(".page-not-found").exists("an unknown admin URL is not found");
    assert.dom(".admin-contents").doesNotExist();
    assert.strictEqual(currentURL(), "/admin/no-such-page");

    await visit("/admin/features/appearance/branding/logo?filter=x");

    assert.dom(".page-not-found").exists("a feature page URL is not found");
    assert.dom(".admin-contents").doesNotExist();
    assert.dom(".admin-features").doesNotExist();
    assert.dom(".admin-feature-item").doesNotExist();
    assert.dom(".error-page").doesNotExist();
    assert.strictEqual(
      currentURL(),
      "/admin/features/appearance/branding/logo?filter=x",
      "keeps the URL"
    );
    assert.deepEqual(permalinkPaths, [
      "/admin/no-such-page",
      "/admin/features/appearance/branding/logo?filter=x",
    ]);
  });

  test("a permalink for a feature page URL still applies", async function (assert) {
    await visit("/admin/features/moved");

    assert.strictEqual(currentURL(), "/faq");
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

  test("feature pages register their trail once", async function (assert) {
    await visit("/admin/features/appearance/branding/fonts");

    assert.deepEqual(breadcrumbLabels(), ["Admin", "Appearance", "Branding"]);

    await click(".admin-feature-item__tab[data-tab-id='logo'] a");

    assert.deepEqual(
      breadcrumbLabels(),
      ["Admin", "Appearance", "Branding"],
      "switching tabs keeps one trail"
    );

    await visit("/admin/features/appearance");

    assert.deepEqual(breadcrumbLabels(), ["Admin", "Appearance"]);

    await visit("/admin/features");

    assert.deepEqual(breadcrumbLabels(), ["Admin", "All features"]);
  });

  test("today's page a feature tab opens leads with the feature's trail", async function (assert) {
    await visit("/admin/config/colors");

    assert.deepEqual(breadcrumbLabels(), [
      "Admin",
      "Appearance",
      "Branding",
      i18n("admin.config.color_palettes.title"),
    ]);
  });

  test("today's page with child routes leads with their feature's trail", async function (assert) {
    await visit("/admin/customize/watched_words/action/block");

    assert.deepEqual(breadcrumbLabels(), [
      "Admin",
      "Community",
      "Moderation",
      i18n("admin.config.watched_words.title"),
    ]);

    await visit("/admin/customize/watched_words/action/censor");

    assert.deepEqual(
      breadcrumbLabels(),
      [
        "Admin",
        "Community",
        "Moderation",
        i18n("admin.config.watched_words.title"),
      ],
      "the trail stays once while the child route changes"
    );
  });

  test("core tabs open loaded routes", async function (assert) {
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

    assert.deepEqual(missing, []);
    assert.dom(".admin-feature-card[data-feature-id='dashboard']").exists();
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

  test("today's pages lead with the trail through Moderation", async function (assert) {
    await visit("/admin/customize/watched_words/action/block");

    assert.deepEqual(breadcrumbLabels(), [
      "Admin",
      "Moderation",
      i18n("admin.config.watched_words.title"),
    ]);
  });
});
