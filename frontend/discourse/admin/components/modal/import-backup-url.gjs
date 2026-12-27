import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import withEventValue from "discourse/helpers/with-event-value";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DButton from "discourse/ui-kit/d-button";
import DModal from "discourse/ui-kit/d-modal";
import { i18n } from "discourse-i18n";

export default class ImportBackupUrlModal extends Component {
  @tracked url = "";
  @tracked loading = false;

  get submitDisabled() {
    return this.loading || !this.url.trim();
  }

  @action
  async importBackup() {
    try {
      this.loading = true;
      await ajax("/admin/backups/import-from-url", {
        type: "POST",
        data: { url: this.url.trim() },
      });
      this.args.model?.importStarted?.(this.url.trim());
      this.args.closeModal();
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.loading = false;
    }
  }

  <template>
    <DModal
      class="admin-import-backup-url-modal"
      @closeModal={{@closeModal}}
      @title={{i18n "admin.backups.import_url.title"}}
    >
      <:body>
        <div class="control-group">
          <div class="label">{{i18n
              "admin.backups.import_url.description"
            }}</div>
          <input
            class="import-backup-url-input"
            placeholder={{i18n "admin.backups.import_url.placeholder"}}
            type="text"
            value={{this.url}}
            {{on "input" (withEventValue (fn (mut this.url)))}}
          />
        </div>
      </:body>

      <:footer>
        <DButton
          class="btn-primary"
          @action={{this.importBackup}}
          @disabled={{this.submitDisabled}}
          @label="admin.backups.import_url.confirm"
        />
        <DButton
          class="btn-flat d-modal-cancel"
          @action={{@closeModal}}
          @label="cancel"
        />
      </:footer>
    </DModal>
  </template>
}
