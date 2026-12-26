import { click, currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

const PALETTE = {
  id: 2,
  name: "Test palette",
  is_base: false,
  base_scheme_id: "Light",
  theme_id: null,
  user_selectable: false,
  colors: [{ name: "primary", hex: "222222", default_hex: "222222" }],
};

const COPY_ID = 3;

function colorPalettes(needs) {
  needs.pretender((server, helper) => {
    server.get("/admin/config/colors", () =>
      helper.response({ palettes: [PALETTE], extras: {} })
    );
    server.get("/admin/config/colors/:id", () => helper.response(PALETTE));
    server.post("/admin/color_schemes.json", () =>
      helper.response({ ...PALETTE, id: COPY_ID, name: "Copy of palette" })
    );
    server.get("/permalink-check.json", () =>
      helper.response({
        found: false,
        html: "<div class='page-not-found'>not found</div>",
      })
    );
    server.get("/admin/features/registry.json", () =>
      helper.response({
        adminFeatures: { redirects: [] },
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

const TAB_URL = "/admin/features/appearance/branding/color-palettes";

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

    test("today's list, and a palette at today's URL", async function (assert) {
      await visit("/admin/config/colors");

      assert.strictEqual(currentURL(), "/admin/config/colors");
      assert.dom(".color-palette").exists({ count: 1 });
      assert.dom(".create-new-palette").hasText(i18n("admin.customize.new"));
      assert.dom(".admin-feature-tab").doesNotExist();

      await click(".color-palette__details h3 a");

      assert.strictEqual(currentURL(), `/admin/config/colors/${PALETTE.id}`);
      assert.dom(`[data-palette-id="${PALETTE.id}"]`).exists();
      assert.dom(".admin-detail-page__breadcrumbs").doesNotExist();

      await click(".admin-config-color-palettes__back a");

      assert.strictEqual(currentURL(), "/admin/config/colors");
    });

    test("a duplicated palette opens at today's URL", async function (assert) {
      await visit(`/admin/config/colors/${PALETTE.id}`);
      await click(".duplicate-palette");

      assert.strictEqual(currentURL(), `/admin/config/colors/${COPY_ID}`);
      assert.dom(".admin-detail-page__breadcrumbs").doesNotExist();
    });

    test("the page under the feature tab is not found", async function (assert) {
      await visit(`${TAB_URL}/${PALETTE.id}`);

      assert.dom(".page-not-found").exists();
      assert.dom(".admin-detail-page__breadcrumbs").doesNotExist();
    });
  }
);

acceptance("Admin - Color palettes feature, list in the tab", function (needs) {
  needs.user({ admin: true });
  needs.site({
    user_themes: [
      { theme_id: 1, name: "Default", default: true, color_scheme_id: 1 },
    ],
  });
  needs.settings({ admin_new_navigation: true });
  colorPalettes(needs);

  test("the tab lists the palettes", async function (assert) {
    await visit(TAB_URL);

    assert.strictEqual(currentURL(), TAB_URL);
    assert.dom(".admin-feature-tab .color-palette").exists({ count: 1 });
    assert
      .dom(".d-page-header .create-new-palette")
      .hasText(i18n("admin.customize.colors.add"));
    assert.dom(".admin-feature-tab__page").doesNotExist();
  });

  test("a palette that doesn't exist opens the tab, also as the first page", async function (assert) {
    pretender.get("/admin/config/colors/99", () => response(404, {}));

    await visit("/admin/config/colors/99");

    assert.strictEqual(currentURL(), TAB_URL);
    assert.dom(".color-palette").exists({ count: 1 });
  });

  test("a palette opens under the tab, and back is the tab", async function (assert) {
    await visit(TAB_URL);
    await click(".color-palette__details h3 a");

    assert.strictEqual(currentURL(), `${TAB_URL}/${PALETTE.id}`);
    assert.dom(`[data-palette-id="${PALETTE.id}"]`).exists();
    assert.deepEqual(
      crumbs(),
      ["Admin", "Appearance", "Branding", "Color palettes"],
      "the feature's trail leads to the tab"
    );
    assert
      .dom(".d-breadcrumbs")
      .exists({ count: 1 }, "a single breadcrumb trail");

    assert
      .dom(".admin-config-color-palettes__back a")
      .hasAttribute("href", TAB_URL, "links to the tab itself");

    await click(".admin-config-color-palettes__back a");

    assert.strictEqual(currentURL(), TAB_URL, "back is the tab");
  });

  test("a palette duplicated from the tab opens under the tab", async function (assert) {
    await visit(TAB_URL);
    await click(".color-palette__details h3 a");
    await click(".duplicate-palette");

    assert.strictEqual(currentURL(), `${TAB_URL}/${COPY_ID}`);
    assert.deepEqual(
      crumbs(),
      ["Admin", "Appearance", "Branding", "Color palettes"],
      "the feature's trail leads to the tab"
    );
    assert
      .dom(".d-breadcrumbs")
      .exists({ count: 1 }, "a single breadcrumb trail");
  });

  test("today's URLs open the tab and the page under it", async function (assert) {
    await visit("/admin/config/colors");

    assert.strictEqual(currentURL(), TAB_URL);
    assert.dom(".admin-feature-tab .color-palette").exists();

    await visit(`/admin/config/colors/${PALETTE.id}`);

    assert.strictEqual(currentURL(), `${TAB_URL}/${PALETTE.id}`);
    assert.dom(`[data-palette-id="${PALETTE.id}"]`).exists();
    assert.dom(".d-breadcrumbs").exists({ count: 1 });

    await visit(`/admin/customize/colors/${PALETTE.id}`);

    assert.strictEqual(currentURL(), `${TAB_URL}/${PALETTE.id}`);
  });
});
