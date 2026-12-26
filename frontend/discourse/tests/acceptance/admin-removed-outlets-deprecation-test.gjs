import { visit } from "@ember/test-helpers";
import { test } from "qunit";
import {
  registerUniversalDeprecationHandler,
  unregisterUniversalDeprecationHandler,
} from "discourse/lib/deprecated";
import { withPluginApi } from "discourse/lib/plugin-api";
import {
  restoreCountingDeprecation,
  skipCountingDeprecation,
} from "discourse/tests/helpers/deprecation-counter";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import {
  disableRaiseOnDeprecation,
  enableRaiseOnDeprecation,
} from "discourse/tests/helpers/raise-on-deprecation";

const PAGES = [
  ["admin-web-hooks", "/admin/api/web_hooks"],
  ["admin-api-keys", "/admin/api/keys"],
  ["admin-config-customize", "/admin/config/customize/themes"],
  ["downloader", "/admin/backups/logs"],
  ["before-backup-list", "/admin/backups/logs"],
  ["admin-customize-email-style-edit", "/admin/customize/email_style/css"],
];

const BACKUPS_TAB = "/admin/features/advanced/backups/backups";

function deprecationId(outletName) {
  return `discourse.plugin-outlet.deprecated.${outletName}`;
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

function captureDeprecations(needs) {
  const ids = [];
  const handler = (message, options) => ids.push(options?.id);

  needs.hooks.beforeEach(() => {
    ids.length = 0;
    disableRaiseOnDeprecation();
    PAGES.forEach(([name]) => skipCountingDeprecation(deprecationId(name)));
    registerUniversalDeprecationHandler(handler);
  });
  needs.hooks.afterEach(() => {
    unregisterUniversalDeprecationHandler(handler);
    PAGES.forEach(([name]) => restoreCountingDeprecation(deprecationId(name)));
    enableRaiseOnDeprecation();
  });

  return ids;
}

function pages(needs) {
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
    server.get("/admin/features/registry.json", () =>
      helper.response({
        adminFeatures: { redirects: [] },
        adminTabSettings: {},
      })
    );
  });
}

acceptance("Admin - Removed page outlets are deprecated", function (needs) {
  needs.user({ admin: true });
  pages(needs);
  const ids = captureDeprecations(needs);

  for (const [outletName, url] of PAGES) {
    test(`${outletName} warns when a connector renders into it`, async function (assert) {
      renderMarker(outletName);
      await visit(url);

      assert
        .dom(".outlet-marker")
        .hasText(outletName, "the connector still renders");
      assert.true(
        ids.includes(deprecationId(outletName)),
        "the outlet deprecation fires"
      );
    });
  }

  test("no outlet deprecation without connectors", async function (assert) {
    for (const [, url] of PAGES) {
      await visit(url);
    }

    assert.deepEqual(
      ids.filter((id) => id?.startsWith("discourse.plugin-outlet.deprecated.")),
      [],
      "no outlet deprecation fires"
    );
  });
});

acceptance(
  "Admin - Removed page outlets are deprecated, new navigation on",
  function (needs) {
    needs.user({ admin: true });
    needs.settings({ admin_new_navigation: true, enable_backups: true });
    pages(needs);
    const ids = captureDeprecations(needs);

    for (const outletName of ["downloader", "before-backup-list"]) {
      test(`${outletName} warns on the Backups tab`, async function (assert) {
        renderMarker(outletName);
        await visit(BACKUPS_TAB);

        assert
          .dom(".outlet-marker")
          .hasText(outletName, "the connector still renders");
        assert.true(
          ids.includes(deprecationId(outletName)),
          "the outlet deprecation fires"
        );
      });
    }
  }
);
