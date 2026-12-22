import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import AdminFeatureBackups from "discourse/admin/components/admin-feature-backups";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

module("Integration | Component | AdminFeatureBackups", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.siteSettings.enable_backups = true;
    this.status = { is_operation_running: false, allow_restore: true };
    pretender.get("/admin/backups/status.json", () => response(this.status));
    pretender.get("/admin/backups.json", () =>
      response([{ filename: "backup.tar.gz", size: 1024 }])
    );
  });

  test("lists the backup files with the operations beside the upload", async function (assert) {
    await render(<template><AdminFeatureBackups @tab="backups" /></template>);

    assert.dom(".d-page-subheader__title").doesNotExist("no repeated title");
    assert.dom(".admin-backups__start").exists();
    assert.dom(".admin-backups-upload").exists();
    assert
      .dom(".backup-item-row")
      .hasAttribute("data-backup-filename", "backup.tar.gz");
  });

  // parity: backups.pbc.restore-disabled-link
  test("restore turned off links to the tab's settings", async function (assert) {
    this.status.allow_restore = false;

    await render(<template><AdminFeatureBackups @tab="backups" /></template>);

    assert
      .dom(".backup-message a")
      .hasAttribute("href", "/admin/features/backups/settings");
  });

  test("the logs tab can cancel a running operation", async function (assert) {
    this.status.is_operation_running = true;
    let cancelled = false;
    pretender.delete("/admin/backups/cancel.json", () => {
      cancelled = true;
      return response({ success: "OK" });
    });
    sinon
      .stub(this.owner.lookup("service:dialog"), "yesNoConfirm")
      .callsFake(({ didConfirm }) => didConfirm());

    await render(<template><AdminFeatureBackups @tab="logs" /></template>);
    assert.dom(".admin-backups-logs").exists();
    await click(".admin-backups__cancel");

    assert.true(cancelled);
    assert.dom(".admin-backups__start").exists("the operation stopped");
  });

  test("a running operation disables the other operations", async function (assert) {
    Object.assign(this.status, {
      is_operation_running: true,
      can_rollback: true,
    });

    await render(<template><AdminFeatureBackups @tab="backups" /></template>);

    assert.dom(".admin-backups__cancel").isEnabled();
    assert.dom(".admin-backups__rollback").isDisabled();
    assert.dom(".admin-backups__toggle-read-only").isDisabled();
    assert.dom(".admin-backups__toggle-site-archived").isDisabled();
  });

  // parity: backups.rollback.refused
  test("a refused rollback says why", async function (assert) {
    this.status.can_rollback = true;
    pretender.post("/admin/backups/rollback.json", () =>
      response({ success: false, message: "Nothing to undo" })
    );
    const dialog = this.owner.lookup("service:dialog");
    sinon
      .stub(dialog, "yesNoConfirm")
      .callsFake(({ didConfirm }) => didConfirm());
    const alert = sinon.stub(dialog, "alert");

    await render(<template><AdminFeatureBackups @tab="backups" /></template>);
    await click(".admin-backups__rollback");

    assert.true(alert.calledOnceWith("Nothing to undo"));
  });
});
