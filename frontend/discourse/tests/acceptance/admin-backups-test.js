import { click, currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import {
  acceptance,
  publishToMessageBus,
} from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

acceptance("Admin - Backups", function (needs) {
  let requests, status;

  needs.user({ admin: true });
  needs.settings({ enable_backups: true });
  needs.hooks.beforeEach(() => {
    requests = [];
    status = {
      is_operation_running: false,
      can_rollback: true,
      allow_restore: true,
    };
  });
  needs.pretender((server, helper) => {
    server.get("/admin/backups/status.json", () => helper.response(status));
    server.get("/admin/backups.json", () =>
      helper.response([{ filename: "backup.tar.gz", size: 1024 }])
    );
    server.post("/admin/backups/backup.tar.gz/restore", () => {
      requests.push("restore");
      return helper.response({ success: "OK" });
    });
    server.delete("/admin/backups/cancel.json", () => {
      requests.push("cancel");
      return helper.response({ success: "OK" });
    });
    server.post("/admin/backups/rollback.json", () => {
      requests.push("rollback");
      return helper.response({ success: false, message: "Nothing to undo" });
    });
  });

  // parity: backups.restore.confirm
  test("restoring asks first, then shows the logs", async function (assert) {
    await visit("/admin/backups");
    await click(".backup-item-menu-trigger");
    await click(".backup-item-row__restore");

    assert
      .dom(".dialog-body")
      .hasText(i18n("admin.backups.operations.restore.confirm"));
    assert.deepEqual(requests, [], "nothing is restored yet");

    await click(".dialog-footer .btn-primary");

    assert.deepEqual(requests, ["restore"]);
    assert.strictEqual(currentURL(), "/admin/features/backups/logs");
  });

  // parity: backups.cancel.confirm
  test("a running operation can be cancelled after a confirmation", async function (assert) {
    status.is_operation_running = true;
    await visit("/admin/backups");
    assert.dom(".admin-backups__start").doesNotExist();

    await click(".admin-backups__cancel");
    assert.deepEqual(requests, [], "nothing is cancelled yet");
    await click(".dialog-footer .btn-primary");

    assert.deepEqual(requests, ["cancel"]);
    assert.dom(".admin-backups__start").exists();
  });

  // parity: backups.rollback.refused
  test("a refused rollback says why", async function (assert) {
    await visit("/admin/backups");
    await click(".admin-backups__rollback");
    assert.deepEqual(requests, [], "nothing is rolled back yet");
    await click(".dialog-footer .btn-primary");

    assert.deepEqual(requests, ["rollback"]);
    assert.dom(".dialog-body").hasText("Nothing to undo");
  });

  // parity: backups.failed
  test("a failed operation says which one failed", async function (assert) {
    status.is_operation_running = true;
    await visit("/admin/backups");
    await publishToMessageBus("/admin/backups/logs", {
      message: "[FAILED]",
      operation: "restore",
    });

    assert
      .dom(".dialog-body")
      .hasText(
        i18n("admin.backups.operations.failed", { operation: "restore" })
      );
    assert.dom(".admin-backups__start").exists();
  });

  // parity: backups.archive-site
  test("archiving the site asks first, undoing it doesn't", async function (assert) {
    const button = ".admin-backups__toggle-site-archived";
    pretender.put("/admin/site_settings/site_archived", ({ requestBody }) => {
      assert.step(requestBody);
      return response({});
    });

    await visit("/admin/backups");
    await click(button);
    assert
      .dom(".dialog-body")
      .hasText(i18n("admin.backups.site_archived.enable.confirm"));
    assert.verifySteps([]);

    await click(".dialog-footer .btn-primary");
    assert.verifySteps(["site_archived=true"]);
    assert
      .dom(button)
      .hasText(i18n("admin.backups.site_archived.disable.label"));

    await click(button);
    assert.verifySteps(["site_archived=false"]);
  });

  // parity: backups.read-only.refused
  test("a refused read-only or archive switch says why and stays off", async function (assert) {
    const refuse = () => response(422, { errors: ["Not now"] });
    pretender.put("/admin/backups/readonly", refuse);
    pretender.put("/admin/site_settings/site_archived", refuse);
    await visit("/admin/backups");

    for (const [name, key] of [
      ["read-only", "read_only"],
      ["site-archived", "site_archived"],
    ]) {
      const button = `.admin-backups__toggle-${name}`;
      await click(button);
      await click(".dialog-footer .btn-primary");
      assert.dom(".dialog-body").includesText("Not now");
      await click(".dialog-footer .btn-primary");
      assert.dom(button).hasText(i18n(`admin.backups.${key}.enable.label`));
    }
  });

  // parity: backups.download.email
  test("downloading sends a link by email, or says why it can't", async function (assert) {
    pretender.put("/admin/backups/backup.tar.gz", () => response({}));
    await visit("/admin/backups");
    await click(".backup-item-row__download");

    assert
      .dom(".dialog-body")
      .hasText(i18n("admin.backups.operations.download.alert"));
    await click(".dialog-footer .btn-primary");

    pretender.put("/admin/backups/backup.tar.gz", () =>
      response(422, { errors: ["The backup is gone"] })
    );
    await click(".backup-item-row__download");
    assert.dom(".dialog-body").includesText("The backup is gone");
  });

  // parity: backups.row.delete-while-running
  test("a backup can't be deleted while an operation runs", async function (assert) {
    status.is_operation_running = true;
    await visit("/admin/backups");
    await click(".backup-item-menu-trigger");

    assert
      .dom(".backup-item-row__delete")
      .isDisabled()
      .hasAttribute("title", i18n("admin.backups.operations.is_running"));
  });
});
