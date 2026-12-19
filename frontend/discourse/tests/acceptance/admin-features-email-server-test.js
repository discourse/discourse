import { currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

const TAB = "/admin/features/site/email-settings/server";

function serverSettings(needs) {
  needs.pretender((server, helper) => {
    server.get("/admin/email/server-settings.json", () =>
      helper.response({
        delivery_method: "smtp",
        settings: [{ name: "address", value: "smtp.example.com" }],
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
  "Admin - Email server feature, new navigation off",
  function (needs) {
    needs.user({ admin: true });
    serverSettings(needs);

    test("today's server settings page stays", async function (assert) {
      await visit("/admin/email/server-settings");

      assert.strictEqual(currentURL(), "/admin/email/server-settings");
      assert.dom("table tr:nth-child(2) td").hasText("smtp.example.com");
      assert.dom(".admin-feature-tab").doesNotExist();
    });
  }
);

acceptance("Admin - Email server feature, new navigation on", function (needs) {
  needs.user({ admin: true });
  needs.settings({ admin_new_navigation: true });
  serverSettings(needs);

  test("the Server tab lists the server settings in place", async function (assert) {
    await visit(TAB);

    assert.strictEqual(currentURL(), TAB);
    assert.dom(".admin-feature-tab__page").doesNotExist();
    assert
      .dom(".admin-feature-tab[data-tab-id='server'] table tr:nth-child(2) th")
      .hasText("address");
    assert
      .dom(".admin-feature-tab[data-tab-id='server'] table tr:nth-child(2) td")
      .hasText("smtp.example.com");
    assert.dom(".admin-feature-tab .admin-controls .btn-primary").exists();
  });

  test("today's server settings URL opens the tab", async function (assert) {
    await visit("/admin/email/server-settings");

    assert.strictEqual(currentURL(), TAB);
    assert.dom(".admin-feature-tab table").exists();
  });
});
