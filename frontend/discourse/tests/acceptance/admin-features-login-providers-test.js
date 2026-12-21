import { currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import PreloadStore from "discourse/lib/preload-store";
import { addAdminFeatureTab } from "discourse/tests/helpers/admin-ia-helpers";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

const PAGE = "/admin/config/login-and-authentication/oauth2";
const TAB = "/admin/features/login-and-authentication/single-sign-on/oauth2";
const EMBED = ".admin-feature-tab__page-embed";

// A plugin's login provider, like discourse-oauth2-basic: a tab on today's
// login provider page, whose settings that page edits (`admin_level: form`).
function loginProvider(needs) {
  needs.hooks.beforeEach(() => {
    PreloadStore.store("adminTabSettings", {
      "single-sign-on/oauth2": {
        form: ["oauth2_client_id", "oauth2_client_secret"],
      },
    });
    addAdminFeatureTab({
      section: "login-and-authentication",
      item: "single-sign-on",
      after: "discourseconnect",
      tab: {
        id: "oauth2",
        name: "OAuth2",
        plugin: "discourse-oauth2-basic",
        route: "adminConfig.login.plugin-tab",
        routeModels: ["oauth2"],
      },
    });
  });
  needs.pretender((server, helper) => {
    server.get("/admin/features/registry.json", () =>
      helper.response({
        adminFeatures: { redirects: [{ from: PAGE, to: TAB }] },
      })
    );
    server.get("/admin/config/site_settings.json", (request) =>
      helper.response({
        site_settings:
          request.queryParams.filter_area === "oauth2"
            ? ["oauth2_client_id", "oauth2_client_secret"].map((setting) => ({
                setting,
                value: "",
                default: "",
                type: "string",
                category: "login",
                plugin: "discourse-oauth2-basic",
              }))
            : [],
      })
    );
  });
}

acceptance("Admin - login provider tabs, new navigation off", function (needs) {
  needs.user({ admin: true });
  loginProvider(needs);

  test("today's page stays and edits the provider's settings", async function (assert) {
    await visit(PAGE);

    assert.strictEqual(currentURL(), PAGE);
    assert.dom("[data-setting='oauth2_client_id']").exists();
    assert.dom(".admin-feature-tab").doesNotExist();
  });
});

acceptance("Admin - login provider tabs, new navigation on", function (needs) {
  needs.user({ admin: true });
  needs.settings({ admin_new_navigation: true });
  loginProvider(needs);

  test("the tab shows the provider's settings in place", async function (assert) {
    await visit(TAB);

    assert.strictEqual(currentURL(), TAB);
    assert.dom(`${EMBED} [data-setting='oauth2_client_id']`).exists();
    assert.dom(`${EMBED} [data-setting='oauth2_client_secret']`).exists();
    assert
      .dom(".admin-feature-tab__page")
      .doesNotExist("no button to today's page, which opens this tab");
  });

  test("today's page opens the tab", async function (assert) {
    await visit(PAGE);

    assert.strictEqual(currentURL(), TAB);
    assert.dom(`${EMBED} [data-setting='oauth2_client_id']`).exists();
  });
});
