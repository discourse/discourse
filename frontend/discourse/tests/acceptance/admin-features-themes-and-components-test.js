import { currentURL, fillIn, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

const FEATURE = "/admin/features/appearance/themes-and-components";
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
        adminFeatures: { features: [], tabs: [], redirects: [] },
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
