import { click, render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import StartBackup from "discourse/admin/components/modal/start-backup";
import ModalContainer from "discourse/components/modal-container";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

module("Integration | Component | Modal | StartBackup", function (hooks) {
  setupRenderingTest(hooks);

  async function openModal(owner, started) {
    await render(<template><ModalContainer /></template>);
    owner.lookup("service:modal").show(StartBackup, {
      model: { startBackup: (withUploads) => started.push(withUploads) },
    });
    await settled();
  }

  // parity: backups.pbc.start-modal.include-uploads
  test("starts a backup with uploads unless they are unticked", async function (assert) {
    const started = [];
    await openModal(this.owner, started);

    assert
      .dom(".start-backup-modal .checkbox-label input")
      .isChecked("uploads are included by default");

    await click(".start-backup-modal .btn-primary");
    assert.deepEqual(started, [true], "starts the backup with uploads");
    assert.dom(".start-backup-modal").doesNotExist("closes the modal");

    await openModal(this.owner, started);
    await click(".start-backup-modal .checkbox-label input");
    await click(".start-backup-modal .btn-primary");
    assert.deepEqual(started, [true, false], "starts it without uploads");
  });

  // parity: backups.pbc.start-modal.s3-warning
  test("warns instead of offering uploads when S3 uploads are left out", async function (assert) {
    this.siteSettings.enable_s3_uploads = true;
    this.siteSettings.include_s3_uploads_in_backups = false;
    await openModal(this.owner, []);

    assert
      .dom(".start-backup-modal .d-modal__body a[href$='/t/-/276535']")
      .exists("links the S3 uploads guide from the warning");
    assert
      .dom(".start-backup-modal .checkbox-label")
      .doesNotExist("there is no uploads checkbox");
  });
});
