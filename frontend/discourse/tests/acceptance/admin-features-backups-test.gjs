import { click, currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { withSilencedDeprecationsAsync } from "discourse/lib/deprecated";
import { withPluginApi } from "discourse/lib/plugin-api";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import {
  acceptance,
  publishToMessageBus,
} from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

const BACKUPS_TAB = "/admin/features/advanced/backups/backups";
const LOGS_TAB = "/admin/features/advanced/backups/logs";
const SETTINGS_TAB = "/admin/features/advanced/backups/settings";
const EMBED = ".admin-feature-tab__page-embed";
const MORE = ".d-page-actions__more";

const OPERATIONS = [
  ".admin-backups__rollback",
  ".admin-backups__toggle-read-only",
  ".admin-backups__toggle-site-archived",
];

function backups(needs) {
  let started;

  needs.hooks.beforeEach(() => {
    started = false;
  });
  needs.pretender((server, helper) => {
    server.get("/admin/backups/status.json", () =>
      helper.response({
        is_operation_running: false,
        can_rollback: false,
        allow_restore: false,
      })
    );
    server.post("/admin/backups/rollback.json", () =>
      helper.response({ success: false, message: "Nothing to undo" })
    );
    server.get("/admin/backups.json", () => helper.response([]));
    server.post("/admin/backups", () => {
      started = true;
      return helper.response({ success: true });
    });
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
  });

  return () => started;
}

function stubStatus(status) {
  pretender.get("/admin/backups/status.json", () =>
    response({
      is_operation_running: false,
      can_rollback: true,
      allow_restore: true,
      ...status,
    })
  );
}

acceptance("Admin - Backups feature, new navigation off", function (needs) {
  needs.user({ admin: true });
  needs.settings({ enable_backups: true });
  backups(needs);

  test("the logs stay at /admin/backups/logs, and the tab is not found", async function (assert) {
    await visit("/admin/backups/logs");

    assert.strictEqual(currentURL(), "/admin/backups/logs");
    assert.dom(".admin-backups-logs").exists();
    assert.dom(".admin-feature-tab").doesNotExist();

    await visit(LOGS_TAB);

    assert.dom(".page-not-found").exists();
    assert.dom(".admin-backups-logs").doesNotExist();
  });

  test("the backups stay at /admin/backups, and the Backups tab is not found", async function (assert) {
    await visit("/admin/backups");

    assert.strictEqual(currentURL(), "/admin/backups");
    assert.dom(".admin-backups-list").exists();
    assert
      .dom(".backup-message a")
      .hasAttribute("href", "/admin/backups/settings?filter=allow_restore");

    await visit(BACKUPS_TAB);

    assert.dom(".page-not-found").exists();
  });

  test("a running operation leaves the header's other operations clickable", async function (assert) {
    stubStatus({ is_operation_running: true });
    await visit("/admin/backups");

    OPERATIONS.forEach((button) => assert.dom(button).isEnabled());
  });
});

acceptance("Admin - Backups feature, new navigation on", function (needs) {
  needs.user({ admin: true });
  needs.settings({ admin_new_navigation: true, enable_backups: true });
  const started = backups(needs);

  test("the Logs tab shows today's logs and backup operations in place", async function (assert) {
    await visit(LOGS_TAB);

    assert.strictEqual(currentURL(), LOGS_TAB);
    assert.dom(`${EMBED} .admin-backups-logs`).exists();
    assert.dom(".d-page-header .admin-backups__start").exists();
    assert.dom(".admin-feature-tab__legacy").doesNotExist();

    await publishToMessageBus("/admin/backups/logs", {
      timestamp: "2026-12-20 04:40:00",
      operation: "backup",
      message: "Dumping the public schema",
    });

    assert
      .dom(`${EMBED} .admin-backups-logs`)
      .includesText("Dumping the public schema");
  });

  test("/admin/backups/logs opens the tab", async function (assert) {
    await visit("/admin/backups/logs");

    assert.strictEqual(currentURL(), LOGS_TAB);
    assert.dom(`${EMBED} .admin-backups-logs`).exists();
  });

  test("the Backups tab shows today's backups and operations in place", async function (assert) {
    await visit(BACKUPS_TAB);

    assert.strictEqual(currentURL(), BACKUPS_TAB);
    assert.dom(".admin-feature-tab__legacy").doesNotExist();
    assert.dom(`${EMBED} .admin-backups-list`).exists();
    assert
      .dom(`${EMBED} .admin-backups-list tbody td`)
      .hasText(i18n("admin.backups.none"), "today's no backups row");
    assert.dom(".d-page-header .admin-backups__start").exists();
    assert
      .dom(".d-page-header .admin-backups-upload")
      .hasClass("btn-default", "Backup is the main button");
    assert.dom(`${EMBED} .d-page-subheader__title`).doesNotExist();
    assert
      .dom(`${EMBED} .backup-message a`)
      .hasAttribute(
        "href",
        SETTINGS_TAB,
        "allow restore opens the Settings tab"
      );

    await click(".admin-backups__start");
    await click(".start-backup-modal .btn-primary");

    assert.true(started(), "the backup started");
    assert.strictEqual(currentURL(), LOGS_TAB);
  });

  test("a running operation disables the other operations", async function (assert) {
    stubStatus({ is_operation_running: true });

    for (const tab of [BACKUPS_TAB, LOGS_TAB]) {
      await visit(tab);

      assert.dom(".admin-backups__cancel").isEnabled();
      await click(MORE);
      OPERATIONS.forEach((button) => assert.dom(button).isDisabled());
    }
  });

  test("a refused rollback says why", async function (assert) {
    stubStatus();
    await visit(BACKUPS_TAB);
    await click(MORE);
    await click(".admin-backups__rollback");
    await click(".dialog-footer .btn-primary");

    assert.dom(".dialog-body").hasText("Nothing to undo");
  });

  test("/admin/backups opens the Backups tab", async function (assert) {
    await visit("/admin/backups");

    assert.strictEqual(currentURL(), BACKUPS_TAB);
    assert.dom(`${EMBED} .admin-backups-list`).exists();
  });

  test("the Backups tab keeps today's downloader and before-backup-list outlets", async function (assert) {
    withPluginApi((api) => {
      api.renderInOutlet(
        "downloader",
        <template>
          <span class="test-downloader">Downloader</span>
        </template>
      );
      api.renderInOutlet(
        "before-backup-list",
        <template>
          <span class="test-before-list">Before</span>
        </template>
      );
    });

    await withSilencedDeprecationsAsync(
      [
        "discourse.plugin-outlet.deprecated.downloader",
        "discourse.plugin-outlet.deprecated.before-backup-list",
      ],
      () => visit(BACKUPS_TAB)
    );

    assert.dom(".d-page-header .test-downloader").exists();
    assert.dom(`${EMBED} .test-before-list`).exists();
  });
});
