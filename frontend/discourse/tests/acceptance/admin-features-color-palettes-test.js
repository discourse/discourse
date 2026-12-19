import { click, currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

const PALETTE = {
  id: 2,
  name: "Test palette",
  is_base: false,
  base_scheme_id: "Light",
  theme_id: null,
  user_selectable: false,
  colors: [{ name: "primary", hex: "222222", default_hex: "222222" }],
};

function colorPalettes(needs) {
  needs.pretender((server, helper) => {
    server.get("/admin/config/colors", () =>
      helper.response({ palettes: [PALETTE], extras: {} })
    );
    server.get("/admin/config/colors/:id", () => helper.response(PALETTE));
    server.get("/permalink-check.json", () =>
      helper.response({
        found: false,
        html: "<div class='page-not-found'>not found</div>",
      })
    );
    server.get("/admin/features/registry.json", () =>
      helper.response({
        adminFeatures: { features: [], tabs: [], redirects: [] },
        adminTabSettings: {},
      })
    );
    server.get("/admin/config/site_settings.json", () =>
      helper.response({ site_settings: [] })
    );
  });
}

function crumbs() {
  return [
    ...document.querySelectorAll(
      ".admin-detail-page__breadcrumbs .d-breadcrumbs__item"
    ),
  ].map((item) => item.textContent.trim());
}

acceptance(
  "Admin - Color palettes feature, new navigation off",
  function (needs) {
    needs.user({ admin: true });
    needs.site({
      user_themes: [
        { theme_id: 1, name: "Default", default: true, color_scheme_id: 1 },
      ],
    });
    colorPalettes(needs);

    test("a palette's page stays at today's URL", async function (assert) {
      await visit("/admin/config/colors");
      await click(".color-palette__details h3 a");

      assert.strictEqual(currentURL(), `/admin/config/colors/${PALETTE.id}`);
      assert.dom(`[data-palette-id="${PALETTE.id}"]`).exists();
      assert.dom(".admin-detail-page__breadcrumbs").doesNotExist();
    });

    test("the page under the feature tab is not found", async function (assert) {
      await visit(
        `/admin/features/appearance/branding/color-palettes/${PALETTE.id}`
      );

      assert.dom(".page-not-found").exists();
      assert.dom(".admin-detail-page__breadcrumbs").doesNotExist();
    });
  }
);

acceptance(
  "Admin - Color palettes feature, detail page under the tab",
  function (needs) {
    needs.user({ admin: true });
    needs.site({
      user_themes: [
        { theme_id: 1, name: "Default", default: true, color_scheme_id: 1 },
      ],
    });
    needs.settings({ admin_new_navigation: true });
    colorPalettes(needs);

    test("a palette opens under the tab", async function (assert) {
      await visit("/admin/config/colors");
      await click(".color-palette__details h3 a");

      assert.strictEqual(
        currentURL(),
        `/admin/features/appearance/branding/color-palettes/${PALETTE.id}`
      );
      assert.dom(`[data-palette-id="${PALETTE.id}"]`).exists();
      assert.deepEqual(
        crumbs(),
        ["Admin", "Appearance", "Branding", "Color palettes"],
        "the feature's trail leads to the tab"
      );
      assert.dom(".d-breadcrumbs").exists({ count: 1 });
    });

    test("today's palette URL keeps today's page", async function (assert) {
      await visit(`/admin/config/colors/${PALETTE.id}`);

      assert.strictEqual(currentURL(), `/admin/config/colors/${PALETTE.id}`);
      assert.dom(".admin-detail-page__breadcrumbs").doesNotExist();
    });
  }
);
