import { tracked } from "@glimmer/tracking";
import EmberObject, { action, set } from "@ember/object";
import { trackedArray } from "@ember/reactive/collections";
import Service, { service } from "@ember/service";
import StartBackupModal from "discourse/admin/components/modal/start-backup";
import Backup from "discourse/admin/models/backup";
import BackupStatus from "discourse/admin/models/backup-status";
import { ajax } from "discourse/lib/ajax";
import { extractError, popupAjaxError } from "discourse/lib/ajax-error";
import { removeValueFromArray } from "discourse/lib/array-tools";
import { bind } from "discourse/lib/decorators";
import getURL from "discourse/lib/get-url";
import PreloadStore from "discourse/lib/preload-store";
import { autoTrackedArray } from "discourse/lib/tracked-tools";
import UppyUpload from "discourse/lib/uppy/uppy-upload";
import { i18n } from "discourse-i18n";

const LOG_CHANNEL = "/admin/backups/logs";
const LIST_CHANNEL = "/admin/backups";

// Backup status, files, logs and operations, shared by today's
// /admin/backups pages and the Backups feature tabs. A page subscribes while
// it's shown and says how to show the logs when an operation starts.
export default class AdminBackups extends Service {
  @service currentUser;
  @service dialog;
  @service messageBus;
  @service modal;
  @service siteSettings;

  @tracked status = null;
  @tracked backups = null;
  @autoTrackedArray logs = [];

  // Owned here so an upload outlives the uploader, which leaving the page or
  // closing the mobile actions menu destroys
  uppyUpload = this.#createUppyUpload();

  #showLogs = null;
  #subscribers = 0;

  get localBackupStorage() {
    return this.siteSettings.backup_location === "local";
  }

  subscribe(showLogs) {
    this.#showLogs = showLogs;
    if (this.#subscribers++ === 0) {
      this.messageBus.subscribe(LOG_CHANNEL, this.onLog);
      this.messageBus.subscribe(LIST_CHANNEL, this.onList);
    }
  }

  unsubscribe() {
    if (--this.#subscribers === 0) {
      this.#showLogs = null;
      this.messageBus.unsubscribe(LOG_CHANNEL, this.onLog);
      this.messageBus.unsubscribe(LIST_CHANNEL, this.onList);
    }
  }

  async loadStatus() {
    const status = await PreloadStore.getAndRemove("operations_status", () =>
      ajax("/admin/backups/status.json")
    );
    this.status = BackupStatus.create({
      isOperationRunning: status.is_operation_running,
      canRollback: status.can_rollback,
      allowRestore: status.allow_restore,
    });
    return this.status;
  }

  async loadBackups() {
    const backups = await Backup.find();
    this.backups = trackedArray(backups.map((backup) => Backup.create(backup)));
    return this.backups;
  }

  async refreshBackups() {
    try {
      await this.loadBackups();
    } catch (error) {
      this.dialog.alert(
        i18n("admin.backups.backup_storage_error", {
          error_message: extractError(error),
        })
      );
    }
  }

  // Logs are pushed over the message bus; a full page load preloads the ones
  // written so far, without the "[SUCCESS]"-style markers.
  async preloadLogs() {
    const preloaded = await PreloadStore.getAndRemove("logs");
    if (preloaded?.length) {
      this.logs.push(
        ...preloaded
          .filter((log) => log.message.length > 0 && log.message[0] !== "[")
          .map((log) => EmberObject.create(log))
      );
    }
  }

  @bind
  onLog(log) {
    if (log.message === "[STARTED]") {
      this.currentUser.set("hideReadOnlyAlert", true);
      this.#setRunning(true);
      this.logs.length = 0;
    } else if (log.message === "[FAILED]") {
      this.#setRunning(false);
      this.dialog.alert(
        i18n("admin.backups.operations.failed", { operation: log.operation })
      );
    } else if (log.message === "[SUCCESS]") {
      this.currentUser.set("hideReadOnlyAlert", false);
      this.#setRunning(false);
      if (log.operation === "restore") {
        // redirect to homepage when the restore is done (session might be lost)
        window.location = getURL("/");
      }
    } else {
      this.logs.push(EmberObject.create(log));
    }
  }

  @bind
  onList(backups) {
    this.backups = trackedArray(backups.map((backup) => Backup.create(backup)));
  }

  @action
  showStartBackupModal() {
    this.modal.show(StartBackupModal, {
      model: { startBackup: this.startBackup },
    });
  }

  @action
  async startBackup(withUploads) {
    this.#showLogs?.();
    const result = await Backup.start(withUploads);
    if (!result.success) {
      this.dialog.alert(result.message);
    }
  }

  @action
  destroyBackup(backup) {
    return this.dialog.yesNoConfirm({
      message: i18n("admin.backups.operations.destroy.confirm"),
      didConfirm: async () => {
        await backup.destroy();
        removeValueFromArray(this.backups, backup);
      },
    });
  }

  @action
  startRestore(backup) {
    this.dialog.yesNoConfirm({
      message: i18n("admin.backups.operations.restore.confirm"),
      didConfirm: () => {
        this.#showLogs?.();
        backup.restore();
      },
    });
  }

  @action
  cancelOperation() {
    this.dialog.yesNoConfirm({
      message: i18n("admin.backups.operations.cancel.confirm"),
      didConfirm: async () => {
        await Backup.cancel();
        this.#setRunning(false);
      },
    });
  }

  @action
  rollback() {
    return this.dialog.yesNoConfirm({
      message: i18n("admin.backups.operations.rollback.confirm"),
      didConfirm: async () => {
        const result = await Backup.rollback();
        if (!result.success) {
          this.dialog.alert(result.message);
        } else {
          // redirect to homepage (session might be lost)
          window.location = getURL("/");
        }
      },
    });
  }

  @action
  async download(backup) {
    try {
      await ajax(`/admin/backups/${backup.filename}`, { type: "PUT" });
      this.dialog.alert(i18n("admin.backups.operations.download.alert"));
    } catch (err) {
      popupAjaxError(err);
    }
  }

  #setRunning(running) {
    if (this.status) {
      set(this.status, "isOperationRunning", running);
    }
  }

  #createUppyUpload() {
    const backups = this;

    return new UppyUpload(backups, {
      id: "uppy-backup-uploader",
      type: "backup",
      uploadRootPath: "/admin/backups",
      uploadUrl: "/admin/backups/upload",
      validateUploadedFilesOptions: { skipValidation: true },

      // local backups
      get useChunkedUploads() {
        return backups.localBackupStorage;
      },

      // direct s3 backups
      useMultipartUploadsIfAvailable: true,

      uploadDone: ({ file_name }) => {
        if (backups.localBackupStorage) {
          backups.dialog.alert(
            i18n("admin.backups.upload.success", { filename: file_name })
          );
        } else {
          backups.refreshBackups();
        }
      },
    });
  }
}
