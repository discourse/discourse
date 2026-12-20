import { currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

const TAB = "/admin/features/appearance/branding/fonts";
const EMBED = ".admin-feature-tab__page-embed";
const FONT_SETTINGS = ["base_font", "heading_font", "default_text_size"];

function fonts(needs) {
  needs.pretender((server, helper) => {
    server.get("/permalink-check.json", () =>
      helper.response({
        found: false,
        html: "<div class='page-not-found'>not found</div>",
      })
    );
    server.get("/admin/features/registry.json", () =>
      helper.response({
        adminFeatures: { features: [], tabs: [], redirects: [] },
        adminTabSettings: { "branding/fonts": { common: FONT_SETTINGS } },
      })
    );
    server.get("/admin/config/site_settings.json", () =>
      helper.response({
        site_settings: FONT_SETTINGS.map((setting) => ({
          setting,
          value: "",
          default: "",
          type: "string",
          category: "required",
        })),
      })
    );
  });
}

acceptance("Admin - Fonts feature, new navigation off", function (needs) {
  needs.user({ admin: true });
  fonts(needs);

  test("the form stays at /admin/config/fonts, and the tab is not found", async function (assert) {
    await visit("/admin/config/fonts");

    assert.strictEqual(currentURL(), "/admin/config/fonts");
    assert.dom(".admin-fonts-form").exists();
    assert.dom(".admin-feature-tab").doesNotExist();

    await visit(TAB);

    assert.dom(".page-not-found").exists();
    assert.dom(".admin-fonts-form").doesNotExist();
  });
});

acceptance("Admin - Fonts feature, new navigation on", function (needs) {
  needs.user({ admin: true });
  needs.settings({ admin_new_navigation: true });
  fonts(needs);

  test("the tab shows today's form in place instead of its settings list", async function (assert) {
    await visit(TAB);

    assert.strictEqual(currentURL(), TAB);
    assert.dom(`${EMBED} .admin-fonts-form`).exists();
    assert
      .dom(`${EMBED} .admin-fonts-form .form-kit__button`)
      .exists("with its own Save button");
    assert.dom(".admin-feature-tab__page").doesNotExist();
    assert
      .dom("[data-setting='base_font']")
      .doesNotExist("the form edits the settings, so they show once");
    assert
      .dom(".admin-feature-tab__advanced")
      .hasText(i18n("admin.new_navigation.tab.advanced", { count: 3 }))
      .hasAttribute("href", "/admin/all-settings?tab=branding%2Ffonts");
  });

  test("/admin/config/fonts opens the tab", async function (assert) {
    await visit("/admin/config/fonts");

    assert.strictEqual(currentURL(), TAB);
    assert.dom(`${EMBED} .admin-fonts-form`).exists();
  });
});
