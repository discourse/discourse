import { visit } from "@ember/test-helpers";
import { test } from "qunit";
import { withSilencedDeprecationsAsync } from "discourse/lib/deprecated";
import { withPluginApi } from "discourse/lib/plugin-api";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

function renderMarker(outletName) {
  withPluginApi((api) => {
    api.renderInOutlet(
      outletName,
      <template>
        <span class="outlet-marker">{{outletName}}</span>
      </template>
    );
  });
}

acceptance("Admin - Page plugin outlets", function (needs) {
  needs.user({ admin: true });

  needs.pretender((server, helper) => {
    server.get("/admin/api/web_hooks", () =>
      helper.response({
        web_hooks: [],
        extras: {
          grouped_event_types: {},
          default_event_types: [],
          content_types: [],
          delivery_statuses: [],
        },
        total_rows_web_hooks: 0,
      })
    );
    server.get("/admin/api/keys", () =>
      helper.response({ keys: [], total_rows_keys: 0 })
    );
    server.get("/admin/config/customize/themes", () =>
      helper.response({ themes: [] })
    );
    server.get("/admin/backups/status.json", () =>
      helper.response({
        is_operation_running: false,
        can_rollback: false,
        allow_restore: false,
      })
    );
    server.get("/admin/backups.json", () => helper.response([]));
    server.get("/admin/email/templates", () =>
      helper.response({
        email_templates: [{ id: "signup", title: "Signup" }],
      })
    );
    server.get("/admin/email/templates/signup", () =>
      helper.response({ email_template: { id: "signup", title: "Signup" } })
    );
    server.get("/admin/config/site_settings.json", () =>
      helper.response({
        site_settings: [
          { setting: "discourse_connect_url", type: "string", value: "" },
        ],
      })
    );
    server.get("/admin/config/colors", () =>
      helper.response({ palettes: [], extras: { default_theme: { id: 1 } } })
    );
    server.get("/admin/customize/email_style", () =>
      helper.response({
        email_style: {
          id: "email-style",
          html: "",
          css: "",
          default_html: "",
          default_css: "",
        },
      })
    );
  });

  // parity: extension-points.outlet.admin-web-hooks
  test("admin-web-hooks wraps the webhooks page", async function (assert) {
    renderMarker("admin-web-hooks");
    await visit("/admin/api/web_hooks");
    assert
      .dom(".admin-webhooks .outlet-marker")
      .hasText("admin-web-hooks", "renders inside the webhooks page");
  });

  // parity: extension-points.outlet.admin-api-keys
  test("admin-api-keys wraps the API keys page", async function (assert) {
    renderMarker("admin-api-keys");
    await visit("/admin/api/keys");
    assert.dom(".outlet-marker").hasText("admin-api-keys");
  });

  // parity: extension-points.outlet.admin-config-customize
  test("admin-config-customize wraps themes and components", async function (assert) {
    renderMarker("admin-config-customize");
    await visit("/admin/config/customize/themes");
    assert.dom(".outlet-marker").hasText("admin-config-customize");
  });

  // parity: extension-points.outlet.downloader
  // parity: extension-points.outlet.before-backup-list
  test("downloader sits in the backups tabs, before-backup-list above the list", async function (assert) {
    renderMarker("downloader");
    renderMarker("before-backup-list");
    await withSilencedDeprecationsAsync(
      "discourse.plugin-outlet.deprecated.downloader",
      () => visit("/admin/backups/logs")
    );
    assert
      .dom(".admin-backups .d-page-header .outlet-marker")
      .hasText("downloader", "downloader renders in the page header tabs");
    assert
      .dom(".admin-backups > .outlet-marker")
      .hasText("before-backup-list", "before-backup-list renders above it");
  });

  // parity: extension-points.outlet.admin-customize-email-style-edit
  test("admin-customize-email-style-edit wraps the email style editor", async function (assert) {
    renderMarker("admin-customize-email-style-edit");
    await visit("/admin/customize/email_style/css");
    assert.dom(".outlet-marker").hasText("admin-customize-email-style-edit");
  });

  // parity: extension-points.outlet.admin-email-templates
  test("admin-email-templates-index and -edit wrap the email templates", async function (assert) {
    renderMarker("admin-email-templates-index");
    renderMarker("admin-email-templates-edit");
    await visit("/admin/email/templates");
    assert.dom(".outlet-marker").hasText("admin-email-templates-index");
    assert.dom(".email-templates-list").doesNotExist();

    await visit("/admin/email/templates/signup");
    assert.dom(".outlet-marker").hasText("admin-email-templates-edit");
    assert.dom(".email-template").doesNotExist();
  });

  // parity: extension-points.outlet.admin-customize-colors-new-button
  test("admin-customize-colors-new-button wraps the New button", async function (assert) {
    renderMarker("admin-customize-colors-new-button");
    await visit("/admin/config/colors");
    assert
      .dom(".d-page-subheader .outlet-marker")
      .hasText("admin-customize-colors-new-button");
    assert.dom(".create-new-palette").doesNotExist();
  });

  // parity: extension-points.outlet.admin-config-area-filtered-site-settings
  test("admin-config-area-filtered-site-settings wraps a login tab's settings", async function (assert) {
    renderMarker("admin-config-area-filtered-site-settings");
    await visit("/admin/config/login-and-authentication/discourseconnect");
    assert
      .dom(".outlet-marker")
      .hasText("admin-config-area-filtered-site-settings");
    assert.dom(".admin-filtered-site-settings").doesNotExist();
  });
});
