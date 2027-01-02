import EmberObject from "@ember/object";
import { settled } from "@ember/test-helpers";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { logIn } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

module("Unit | Service | admin-backups", function (hooks) {
  setupTest(hooks);

  hooks.beforeEach(function () {
    this.currentUser = logIn(this.owner);
    this.backups = this.owner.lookup("service:admin-backups");
    this.backups.status = EmberObject.create({ isOperationRunning: false });
  });

  test("[STARTED] clears the logs and marks the operation as running", function (assert) {
    const logs = this.backups.logs;
    logs.push(EmberObject.create({ message: "existing log" }));

    this.backups.onLog({ message: "[STARTED]" });

    assert.true(this.currentUser.get("hideReadOnlyAlert"));
    assert.true(this.backups.status.isOperationRunning);
    assert.strictEqual(logs.length, 0, "existing log entries are removed");
    assert.strictEqual(
      this.backups.logs,
      logs,
      "the existing tracked array object is preserved"
    );
  });

  test("[FAILED] stops the operation and says which one failed", function (assert) {
    const alert = sinon.stub(this.owner.lookup("service:dialog"), "alert");
    this.backups.status.isOperationRunning = true;

    this.backups.onLog({ message: "[FAILED]", operation: "restore" });

    assert.false(this.backups.status.isOperationRunning);
    assert.true(
      alert.calledWith(
        i18n("admin.backups.operations.failed", { operation: "restore" })
      )
    );
  });

  test("a confirmed restore shows the logs of the page that asked", async function (assert) {
    let restored = false;
    pretender.post("/admin/backups/backup.tar.gz/restore", () => {
      restored = true;
      return response({ success: "OK" });
    });
    sinon
      .stub(this.owner.lookup("service:dialog"), "yesNoConfirm")
      .callsFake(({ didConfirm }) => didConfirm());
    const showLogs = sinon.spy();
    this.backups.subscribe(showLogs);

    this.backups.onList([{ filename: "backup.tar.gz" }]);
    this.backups.startRestore(this.backups.backups[0]);
    await settled();
    this.backups.unsubscribe();

    assert.true(showLogs.calledOnce);
    assert.true(restored);
  });
});
