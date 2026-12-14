/* eslint-disable ember/no-tracked-properties-from-args */
import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { cancel } from "@ember/runloop";
import { trustHTML } from "@ember/template";
import BackupCodes from "discourse/components/backup-codes";
import discourseLater from "discourse/lib/later";
import DButton from "discourse/ui-kit/d-button";
import DConditionalLoadingSection from "discourse/ui-kit/d-conditional-loading-section";
import DModal from "discourse/ui-kit/d-modal";
import { i18n } from "discourse-i18n";

export default class SecondFactorBackupEdit extends Component {
  @tracked loading = false;
  @tracked errorMessage;
  @tracked successMessage;
  @tracked
  backupEnabled = this.args.model.secondFactor.second_factor_backup_enabled;
  @tracked
  remainingCodes =
    this.args.model.secondFactor.second_factor_remaining_backup_codes;
  @tracked backupCodes;

  #hideCopyMessageTimer;

  willDestroy() {
    super.willDestroy(...arguments);
    cancel(this.#hideCopyMessageTimer);
  }

  @action
  copyBackupCode(successful) {
    if (successful) {
      this.successMessage = i18n(
        "user.second_factor_backup.copied_to_clipboard"
      );
    } else {
      this.errorMessage = i18n(
        "user.second_factor_backup.copy_to_clipboard_error"
      );
    }
    this._hideCopyMessage();
  }

  @action
  generateSecondFactorCodes() {
    this.loading = true;
    this.args.model.secondFactor
      .generateSecondFactorCodes()
      .then((response) => {
        if (response.error) {
          this.errorMessage = response.error;
          return;
        }

        this.args.model.markDirty();
        this.errorMessage = null;
        this.backupCodes = response.backup_codes;
        this.args.model.setBackupEnabled(true);
        this.backupEnabled = true;
        this.remainingCodes = response.backup_codes.length;
        this.args.model.setCodesRemaining(this.remainingCodes);
      })
      .catch((error) => {
        this.args.closeModal();
        this.args.model.onError(error);
      })
      .finally(() => (this.loading = false));
  }

  _hideCopyMessage() {
    cancel(this.#hideCopyMessageTimer);
    this.#hideCopyMessageTimer = discourseLater(() => {
      this.successMessage = null;
      this.errorMessage = null;
    }, 2000);
  }

  <template>
    <DModal
      class="second-factor-backup-edit-modal"
      @closeModal={{@closeModal}}
      @title={{i18n "user.second_factor_backup.title"}}
    >
      <:body>
        {{#if this.successMessage}}
          <div class="alert alert-success">
            {{this.successMessage}}
          </div>
        {{/if}}

        {{#if this.errorMessage}}
          <div class="alert alert-error">
            {{this.errorMessage}}
          </div>
        {{/if}}

        <DConditionalLoadingSection @isLoading={{this.loading}}>
          {{#if this.backupCodes}}
            <h3>{{i18n "user.second_factor_backup.codes.title"}}</h3>
            <p>{{i18n "user.second_factor_backup.codes.description"}}</p>
            <BackupCodes
              @backupCodes={{this.backupCodes}}
              @copyBackupCode={{this.copyBackupCode}}
            />
          {{/if}}
        </DConditionalLoadingSection>

        {{#if this.backupEnabled}}
          {{trustHTML
            (i18n
              "user.second_factor_backup.remaining_codes"
              count=this.remainingCodes
            )
          }}
        {{else}}
          {{trustHTML (i18n "user.second_factor_backup.not_enabled")}}
        {{/if}}
      </:body>
      <:footer>
        <div class="actions">
          {{#if this.backupEnabled}}
            <DButton
              class="btn-primary"
              @action={{this.generateSecondFactorCodes}}
              @icon="arrow-rotate-right"
              @isLoading={{this.loading}}
              @label="user.second_factor_backup.regenerate"
              @type="submit"
            />
          {{else}}
            <DButton
              class="btn-primary"
              @action={{this.generateSecondFactorCodes}}
              @disabled={{this.loading}}
              @label="user.second_factor_backup.enable"
              @type="submit"
            />
          {{/if}}
        </div>
      </:footer>
    </DModal>
  </template>
}
