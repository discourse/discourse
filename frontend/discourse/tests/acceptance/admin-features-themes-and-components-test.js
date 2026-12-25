import { click, currentURL, fillIn, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

const FEATURE = "/admin/features/appearance/themes-and-components";
const THEMES = `${FEATURE}/themes`;
const COMPONENTS = `${FEATURE}/components`;
const THEME_SITE_SETTINGS = `${FEATURE}/theme-site-settings`;

function themesAndComponents(needs) {
  needs.site({
    user_themes: [{ theme_id: 1, name: "Horizon", default: true }],
  });
  // the theme site settings help names the current theme
  needs.hooks.beforeEach(() => {
    const meta = document.createElement("meta");
    meta.name = "discourse_theme_id";
    meta.content = "1";
    document.head.appendChild(meta);
  });
  needs.hooks.afterEach(() => {
    document
      .querySelectorAll("meta[name='discourse_theme_id']")
      .forEach((el) => el.remove());
  });
  needs.pretender((server, helper) => {
    server.get("/admin/config/customize/themes", () =>
      helper.response({
        themes: [
          {
            id: 1,
            name: "Horizon",
            component: false,
            default: true,
            user_selectable: true,
          },
        ],
      })
    );
    server.get("/admin/config/customize/components", (request) => {
      const components = [
        { id: 1, name: "Air", parent_themes: [], enabled: true },
        { id: 2, name: "Ground", parent_themes: [], enabled: true },
      ];
      const name = request.queryParams.name?.toLowerCase();
      return helper.response({
        components: name
          ? components.filter((c) => c.name.toLowerCase().includes(name))
          : components,
        has_more: false,
      });
    });
    server.get("/admin/themes", () => {
      const theme = {
        enabled: true,
        supported: true,
        settings: [],
        theme_fields: [],
        child_themes: [],
        parent_themes: [],
      };
      return helper.response({
        themes: [
          { ...theme, id: 1, name: "Horizon", component: false },
          { ...theme, id: 2, name: "Ground", component: true },
        ],
        extras: { color_schemes: [], locale: "en" },
      });
    });
    server.get("/admin/config/customize/theme-site-settings.json", () =>
      helper.response({
        themeable_site_settings: [
          { humanized_name: "Enable welcome banner", name: "banner" },
        ],
        themes_with_site_setting_overrides: {
          enable_welcome_banner: {
            humanized_name: "Enable welcome banner",
            description: "Shows a banner",
            default: true,
            themes: [{ theme_id: 1, theme_name: "Horizon", value: false }],
          },
        },
      })
    );
    server.get("/admin/features/registry.json", () =>
      helper.response({
        adminFeatures: { redirects: [] },
        adminTabSettings: {},
      })
    );
  });
}

acceptance(
  "Admin - Themes and components feature, new navigation off",
  function (needs) {
    needs.user({ admin: true });
    themesAndComponents(needs);

    test("today's themes page stays", async function (assert) {
      await visit("/admin/config/customize/themes");

      assert.strictEqual(currentURL(), "/admin/config/customize/themes");
      assert.dom(".themes-cards-container").includesText("Horizon");
      assert.dom(".admin-feature-tab").doesNotExist();
    });

    test("a theme's page has no breadcrumbs", async function (assert) {
      await visit("/admin/customize/themes/1");

      assert.dom(".admin-customize-themes-show").exists();
      assert.dom(".d-breadcrumbs").doesNotExist();
    });

    test("today's components and theme site settings pages stay", async function (assert) {
      await visit("/admin/config/customize/components");

      assert.strictEqual(currentURL(), "/admin/config/customize/components");
      assert.dom(".component-list").includesText("Air");
      assert.dom(".admin-feature-tab").doesNotExist();

      await visit("/admin/config/customize/theme-site-settings");

      assert.strictEqual(
        currentURL(),
        "/admin/config/customize/theme-site-settings"
      );
      assert.dom(".theme-site-settings").includesText("Horizon");
      assert.dom(".admin-feature-tab").doesNotExist();
    });
  }
);

acceptance(
  "Admin - Themes and components feature, new navigation on",
  function (needs) {
    needs.user({ admin: true });
    needs.settings({ admin_new_navigation: true });
    themesAndComponents(needs);

    test("the Themes tab lists the themes in place", async function (assert) {
      await visit(THEMES);

      assert.strictEqual(currentURL(), THEMES);
      assert.dom(".admin-feature-tab__page").doesNotExist();
      assert
        .dom(".admin-feature-tab[data-tab-id='themes'] .themes-cards-container")
        .includesText("Horizon");
      assert.dom(".admin-install-theme-modal").doesNotExist();
    });

    test("a theme's and a component's page lead with their tab's breadcrumbs", async function (assert) {
      const crumbs = () =>
        [...document.querySelectorAll(".d-breadcrumbs__item")].map((item) =>
          item.textContent.trim()
        );
      const feature = ["Admin", "Appearance", "Themes & components"];

      await visit("/admin/customize/themes/1");

      assert.deepEqual(crumbs(), [...feature, "Themes"]);
      assert
        .dom(".d-breadcrumbs__item:last-child a")
        .hasAttribute("href", THEMES);

      await visit("/admin/customize/components/2");

      assert.deepEqual(crumbs(), [...feature, "Components"]);
    });

    // parity: themes.install.auto-open
    test("a theme install link opens the install modal in the tab, and dismissing it clears the link", async function (assert) {
      await visit(`${THEMES}?repoName=testName&repoUrl=testUrl`);

      assert.true(currentURL().startsWith(`${THEMES}?`));
      assert.dom(".admin-feature-tab .themes-cards-container").exists();
      assert.dom(".admin-install-theme-modal").exists();
      assert.dom(".install-theme code").hasText("testUrl");

      await click(".d-modal-cancel");

      assert.strictEqual(currentURL(), THEMES);
    });

    test("today's themes URLs open the tab, keeping a theme install link", async function (assert) {
      await visit("/admin/config/customize/themes");

      assert.strictEqual(currentURL(), THEMES);
      assert.dom(".admin-feature-tab .themes-cards-container").exists();

      await visit("/admin/customize/themes");

      assert.strictEqual(currentURL(), THEMES);
    });

    test("today's themes URL with a theme install link opens the tab with it", async function (assert) {
      await visit(
        "/admin/config/customize/themes?repoUrl=testUrl&repoName=testName"
      );

      assert.true(currentURL().startsWith(`${THEMES}?`));
      assert.dom(".install-theme code").hasText("testUrl");

      await click(".d-modal-cancel");

      assert.strictEqual(currentURL(), THEMES);
    });

    test("the Components tab lists the components in place, with its filters in the URL", async function (assert) {
      await visit(COMPONENTS);

      assert.strictEqual(currentURL(), COMPONENTS);
      assert.dom(".admin-feature-tab__page").doesNotExist();
      assert
        .dom(".admin-feature-tab[data-tab-id='components'] .component-list")
        .includesText("Ground");

      await fillIn(".d-filter-controls__input", "air");

      assert.strictEqual(currentURL(), `${COMPONENTS}?filter=air`);
      assert.dom(".component-list").doesNotIncludeText("Ground");

      await visit(THEME_SITE_SETTINGS);
      await visit(`${COMPONENTS}?status=unused`);

      assert.strictEqual(currentURL(), `${COMPONENTS}?status=unused`);
      assert.dom(".d-filter-controls__dropdown").hasValue("unused");
    });

    test("the Theme site settings tab lists the overrides in place", async function (assert) {
      await visit(THEME_SITE_SETTINGS);

      assert.strictEqual(currentURL(), THEME_SITE_SETTINGS);
      assert.dom(".admin-feature-tab__page").doesNotExist();
      assert
        .dom(
          ".admin-feature-tab[data-tab-id='theme-site-settings'] .theme-site-settings"
        )
        .includesText("Horizon");
    });

    test("today's URLs open the tabs, keeping the components filter", async function (assert) {
      await visit("/admin/config/customize/components?filter=air");

      assert.strictEqual(currentURL(), `${COMPONENTS}?filter=air`);
      assert.dom(".d-filter-controls__input").hasValue("air");
      assert.dom(".component-list").doesNotIncludeText("Ground");

      await visit("/admin/config/customize/theme-site-settings");

      assert.strictEqual(currentURL(), THEME_SITE_SETTINGS);
      assert.dom(".admin-feature-tab .theme-site-settings").exists();
    });
  }
);
