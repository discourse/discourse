import { currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

const TAB = "/admin/features/appearance/interface-and-layout/welcome-banner";
const EMBED = ".admin-feature-tab__page-embed";

function welcomeBanner(needs) {
  needs.pretender((server, helper) => {
    server.get("/admin/config/welcome-banner/themes-with-setting.json", () =>
      helper.response({
        themes: [{ id: 1, name: "Horizon", enable_welcome_banner: true }],
      })
    );
    server.get("/admin/customize/site_texts/:id", (request) =>
      helper.response({ site_text: { id: request.params.id, value: "" } })
    );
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
  });
}

acceptance(
  "Admin - Welcome banner feature, new navigation off",
  function (needs) {
    needs.user({ admin: true });
    welcomeBanner(needs);

    test("the form stays at /admin/config/welcome-banner, and the tab is not found", async function (assert) {
      await visit("/admin/config/welcome-banner");

      assert.strictEqual(currentURL(), "/admin/config/welcome-banner");
      assert.dom(".admin-welcome-banner-form").exists();
      assert.dom(".admin-feature-tab").doesNotExist();

      await visit(TAB);

      assert.dom(".page-not-found").exists();
      assert.dom(".admin-welcome-banner-form").doesNotExist();
    });
  }
);

acceptance(
  "Admin - Welcome banner feature, new navigation on",
  function (needs) {
    needs.user({ admin: true });
    needs.settings({ admin_new_navigation: true });
    welcomeBanner(needs);

    test("the tab shows today's form in place", async function (assert) {
      await visit(TAB);

      assert.strictEqual(currentURL(), TAB);
      assert.dom(`${EMBED} .admin-welcome-banner-form`).exists();
      assert
        .dom(`${EMBED} .admin-welcome-banner-form .form-kit__button`)
        .exists("with its own Save button");
    });

    test("/admin/config/welcome-banner opens the tab", async function (assert) {
      await visit("/admin/config/welcome-banner");

      assert.strictEqual(currentURL(), TAB);
      assert.dom(`${EMBED} .admin-welcome-banner-form`).exists();
    });
  }
);
