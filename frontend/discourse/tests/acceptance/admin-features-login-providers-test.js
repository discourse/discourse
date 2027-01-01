import { currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import PreloadStore from "discourse/lib/preload-store";
import { addAdminFeatureTab } from "discourse/tests/helpers/admin-ia-helpers";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

const PAGE = "/admin/config/login-and-authentication/oauth2";
const TAB = "/admin/features/login-and-authentication/single-sign-on/oauth2";
const FORM = ".admin-feature-tab .admin-settings-form";
const SETTINGS = [
  "oauth2_client_id",
  "oauth2_authorize_url",
  "oauth2_client_secret",
];

// A plugin's login provider, like discourse-oauth2-basic: today's login
// provider page edits its settings (`admin_level: form`); its tab shows them
// as a simple form in the cards it declares.
function loginProvider(needs) {
  needs.hooks.beforeEach(() => {
    PreloadStore.store("adminTabSettings", {
      "single-sign-on/oauth2": {
        form: SETTINGS,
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
        groups: [
          { id: "credentials", settings: ["oauth2_client_id"] },
          { id: "provider", settings: ["oauth2_authorize_url"] },
        ],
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
          (request.queryParams.filter_area ?? "oauth2") === "oauth2"
            ? SETTINGS.map((setting) => ({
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

  test("the tab shows the provider's settings as a simple form in its cards", async function (assert) {
    await visit(TAB);

    assert.strictEqual(currentURL(), TAB);
    assert
      .dom(`${FORM} [data-group='credentials'] .admin-config-area-card__title`)
      .hasText(i18n("admin.new_navigation.settings_form.groups.credentials"));
    assert
      .dom(`${FORM} [data-group='credentials'] [data-name='oauth2_client_id']`)
      .exists();
    assert
      .dom(`${FORM} [data-group='provider'] .admin-config-area-card__title`)
      .hasText(i18n("admin.new_navigation.settings_form.groups.provider"));
    assert
      .dom(`${FORM} [data-group='provider'] [data-name='oauth2_authorize_url']`)
      .exists();
    assert
      .dom(`${FORM} [data-name='oauth2_client_secret']`)
      .exists("the provider's other settings follow in a card of their own");
    assert
      .dom(".admin-feature-tab__page-embed")
      .doesNotExist("today's page isn't embedded");
    assert
      .dom(".admin-feature-tab__page")
      .doesNotExist("no button to today's page, which opens this tab");
  });

  test("today's page opens the tab", async function (assert) {
    await visit(PAGE);

    assert.strictEqual(currentURL(), TAB);
    assert.dom(`${FORM} [data-name='oauth2_client_id']`).exists();
  });
});
