import { click, currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import sinon from "sinon";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import formKit from "discourse/tests/helpers/form-kit-helper";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

acceptance("Admin - Color palettes", function (needs) {
  const OCEAN = "[data-palette-id='7']";
  let defaultTheme;
  let deleted;

  needs.user({ admin: true });
  needs.site({
    user_themes: [{ theme_id: 1, name: "Foundation", default: true }],
  });
  needs.hooks.beforeEach(() => {
    deleted = false;
    defaultTheme = { id: 1, name: "Foundation", color_scheme_id: 8 };
  });
  needs.pretender((server, helper) => {
    server.get("/admin/config/colors", () =>
      helper.response({
        palettes: [
          { id: 7, name: "Ocean", colors: [], is_base: false },
          { id: 8, name: "Forest", colors: [], is_base: false },
        ],
        extras: { default_theme: defaultTheme },
      })
    );
    server.put("/admin/color_schemes/7.json", () => helper.response(500, {}));
    server.delete("/admin/color_schemes/7", () => {
      deleted = true;
      return helper.response({});
    });
  });

  async function openMenu() {
    await visit("/admin/config/colors");
    await click(`${OCEAN} .fk-d-menu__trigger`);
  }

  // parity: color-palettes.list.delete
  test("deletes a palette after a confirmation", async function (assert) {
    await openMenu();
    await click(".dropdown-menu .--danger");

    assert
      .dom(".dialog-header")
      .includesText(i18n("admin.customize.colors.delete_confirm"));
    await click(".dialog-footer .btn-danger");

    assert.true(deleted);
    assert.dom(OCEAN).doesNotExist();
    assert.dom(".color-palette").exists({ count: 1 });
  });

  // parity: color-palettes.list.theme-default.failed
  test("says when a palette can't be made the default", async function (assert) {
    await openMenu();
    await click(".btn-palette-default");

    assert.dom(".dialog-body").hasText("Error setting color palette as active");
    assert
      .dom(`${OCEAN} .theme-card__badge.--default`)
      .doesNotExist("the badge stays where it was");
  });

  // parity: color-palettes.list.preferences-warning
  test("warns admins whose own theme isn't the default one", async function (assert) {
    defaultTheme = { ...defaultTheme, id: 99, name: "Horizon" };
    await visit("/admin/config/colors");

    assert.dom(".color-palette__warning").includesText("Horizon");
    assert
      .dom(".color-palette__warning a")
      .hasAttribute("href", "/my/preferences/interface");
  });

  // parity: color-palettes.show.missing
  test("a palette that doesn't exist opens the list", async function (assert) {
    pretender.get("/admin/config/colors/99", () => response(404, {}));
    await visit("/admin/config/colors/99");

    assert.strictEqual(
      currentURL(),
      "/admin/features/color-palettes/color-palettes"
    );
  });

  // parity: color-palettes.show.save.refused
  test("a refused name says why and keeps editing", async function (assert) {
    const toasts = this.owner.lookup("service:toasts");
    const errorToast = sinon.spy(toasts.error);
    sinon.replaceGetter(toasts, "error", () => errorToast);
    pretender.get("/admin/config/colors/7", () =>
      response({ id: 7, name: "Ocean", colors: [], is_base: false })
    );
    pretender.put("/admin/color_schemes/7.json", () =>
      response(422, { errors: ["Name is taken"] })
    );
    await visit("/admin/config/colors/7");
    await click(".admin-config-color-palettes__edit-name");
    await formKit().field("name").fillIn("Forest");
    await click(".admin-config-color-palettes__save-name");

    assert.true(
      errorToast.lastCall.args[0].data.message.includes("Name is taken")
    );
    assert.form().field("name").hasValue("Forest");
  });
});
