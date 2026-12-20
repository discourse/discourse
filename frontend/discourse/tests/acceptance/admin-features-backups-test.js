import { click, currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import {
  acceptance,
  publishToMessageBus,
} from "discourse/tests/helpers/qunit-helpers";

const LOGS_TAB = "/admin/features/advanced/backups/logs";
const EMBED = ".admin-feature-tab__page-embed";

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
        adminFeatures: { features: [], tabs: [], redirects: [] },
        adminTabSettings: {},
      })
    );
  });

  return () => started;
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
});

acceptance("Admin - Backups feature, new navigation on", function (needs) {
  needs.user({ admin: true });
  needs.settings({ admin_new_navigation: true, enable_backups: true });
  const started = backups(needs);

  test("the Logs tab shows today's logs and backup operations in place", async function (assert) {
    await visit(LOGS_TAB);

    assert.strictEqual(currentURL(), LOGS_TAB);
    assert.dom(`${EMBED} .admin-backups-logs`).exists();
    assert.dom(`${EMBED} .admin-backups__start`).exists();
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

  test("the Backups tab still opens /admin/backups, where starting a backup opens the Logs tab", async function (assert) {
    await visit("/admin/features/advanced/backups/backups");

    assert.strictEqual(currentURL(), "/admin/backups");

    await click(".admin-backups__start");
    await click(".start-backup-modal .btn-primary");

    assert.true(started(), "the backup started");
    assert.strictEqual(currentURL(), LOGS_TAB);
  });
});
