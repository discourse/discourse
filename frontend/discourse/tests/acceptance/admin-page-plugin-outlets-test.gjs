import { visit } from "@ember/test-helpers";
import { test } from "qunit";
import { withSilencedDeprecationsAsync } from "discourse/lib/deprecated";
import { withPluginApi } from "discourse/lib/plugin-api";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

// The outlets are deprecated; this file pins that they still render.
function visitSilenced(url, ...outletNames) {
  return withSilencedDeprecationsAsync(
    outletNames.map((name) => `discourse.plugin-outlet.deprecated.${name}`),
    () => visit(url)
  );
}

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
    await visitSilenced("/admin/api/web_hooks", "admin-web-hooks");
    assert
      .dom(".admin-webhooks .outlet-marker")
      .hasText("admin-web-hooks", "renders inside the webhooks page");
  });

  // parity: extension-points.outlet.admin-api-keys
  test("admin-api-keys wraps the API keys page", async function (assert) {
    renderMarker("admin-api-keys");
    await visitSilenced("/admin/api/keys", "admin-api-keys");
    assert.dom(".outlet-marker").hasText("admin-api-keys");
  });

  // parity: extension-points.outlet.admin-config-customize
  test("admin-config-customize wraps themes and components", async function (assert) {
    renderMarker("admin-config-customize");
    await visitSilenced(
      "/admin/config/customize/themes",
      "admin-config-customize"
    );
    assert.dom(".outlet-marker").hasText("admin-config-customize");
  });

  // parity: extension-points.outlet.downloader
  // parity: extension-points.outlet.before-backup-list
  test("downloader sits in the backups tabs, before-backup-list above the list", async function (assert) {
    renderMarker("downloader");
    renderMarker("before-backup-list");
    await visitSilenced(
      "/admin/backups/logs",
      "downloader",
      "before-backup-list"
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
    await visitSilenced(
      "/admin/customize/email_style/css",
      "admin-customize-email-style-edit"
    );
    assert.dom(".outlet-marker").hasText("admin-customize-email-style-edit");
  });
});
