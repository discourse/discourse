/* eslint-disable ember/no-tracked-properties-from-args */
import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "discourse/lib/service";
import { trustHTML } from "@ember/template";
import { isEmpty } from "@ember/utils";
import AdminPenaltyPostAction from "discourse/admin/components/admin-penalty-post-action";
import AdminPenaltyReason from "discourse/admin/components/admin-penalty-reason";
import AdminPenaltySimilarUsers from "discourse/admin/components/admin-penalty-similar-users";
import DsaModeration from "discourse/components/dsa-moderation";
import { extractError } from "discourse/lib/ajax-error";
import DFutureDateInput from "discourse/ui-kit/d-future-date-input";
import DModal from "discourse/ui-kit/d-modal";
import I18n, { i18n } from "discourse-i18n";
import DialogService from "discourse/dialog-holder/services/dialog";
import SiteSettingsService from "discourse/services/site-settings";

export default class PenalizeUser extends Component {
  @service(() => DialogService) dialog;
  @service(() => SiteSettingsService) siteSettings;

  @tracked penalizeUntil = this.args.model.user.next_penalty;
  @tracked penalizing = false;
  @tracked confirmClose = false;

  @tracked otherUserIds = [];
  @tracked postAction = this.args.model.postId ? "delete" : "none";
  @tracked postEdit = this.args.model.postEdit;
  @tracked flash;
  @tracked reason;
  @tracked reasonKey;
  @tracked message;
  @tracked readyToDeleteAll = false;
  @tracked removeProfileContent = false;
  #beforeCompleted = false;

  constructor() {
    super(...arguments);
    if (this.postEdit && this.siteSettings.penalty_include_post_message) {
      this.message = `-------------------\n${this.postEdit}\n-------------------`;
    }
  }

  get modalTitle() {
    if (this.args.model.penaltyType === "suspend") {
      return "admin.user.suspend_modal_title";
    } else if (this.args.model.penaltyType === "silence") {
      return "admin.user.silence_modal_title";
    }
  }

  get buttonLabel() {
    if (this.args.model.penaltyType === "suspend") {
      return "admin.user.suspend";
    } else if (this.args.model.penaltyType === "silence") {
      return "admin.user.silence";
    }
  }

  get penaltyHistory() {
    return I18n.messageFormat("admin.user.penalty_history_MF", {
      SUSPENDED: this.args.model.user.penalty_counts?.suspended,
      SILENCED: this.args.model.user.penalty_counts?.silenced,
    });
  }

  get canPenalize() {
    if (this.args.model.penaltyType === "suspend") {
      return this.args.model.user.canSuspend;
    } else if (this.args.model.penaltyType === "silence") {
      return this.args.model.user.canSilence;
    }
    return false;
  }

  get submitDisabled() {
    return (
      this.penalizing ||
      isEmpty(this.penalizeUntil) ||
      !this.reason ||
      (this.postAction === "delete_all" && !this.readyToDeleteAll)
    );
  }

  @action
  setReason(reason, reasonKey) {
    this.reason = reason;
    this.reasonKey = reasonKey;
  }

  @action
  async penalizeUser(additionalData = {}) {
    if (this.submitDisabled) {
      return;
    }
    this.penalizing = true;
    this.confirmClose = true;

    let result;
    try {
      if (this.args.model.before && !this.#beforeCompleted) {
        await this.args.model.before();
        this.#beforeCompleted = true;
      }

      const opts = {
        reason: this.reason,
        ...(this.reasonKey && { reason_key: this.reasonKey }),
        message: this.message,
        post_id: this.args.model.postId,
        post_action: this.postAction,
        post_edit: this.postEdit,
        other_user_ids: this.otherUserIds,
        reviewable_id: this.args.model.reviewableId,
        remove_profile_content:
          this.args.model.canRemoveProfileContent && this.removeProfileContent,
        ...additionalData,
      };

      if (this.args.model.penaltyType === "suspend") {
        opts.suspend_until = this.penalizeUntil;
        result = await (this.args.model.perform
          ? this.args.model.perform(opts)
          : this.args.model.user.suspend(opts));
      } else if (this.args.model.penaltyType === "silence") {
        opts.silenced_till = this.penalizeUntil;
        result = await (this.args.model.perform
          ? this.args.model.perform(opts)
          : this.args.model.user.silence(opts));
      } else {
        // eslint-disable-next-line no-console
        console.error("Unknown penalty type:", this.args.model.penaltyType);
      }
      this.args.closeModal({ success: true });
      if (this.args.model.successCallback) {
        await this.args.model.successCallback({
          ...result,
          shouldDeleteAllPosts:
            this.postAction === "delete_all" && this.readyToDeleteAll,
        });
      }
    } catch (error) {
      this.flash = result ? extractError(result) : extractError(error);
    } finally {
      this.penalizing = false;
    }
  }

  @action
  async cancelPenalty() {
    if (await this.warnBeforeClosing()) {
      this.args.closeModal({ success: false });
    }
  }

  @action
  async warnBeforeClosing() {
    if (this.penalizing) {
      return false;
    }

    if (!this.confirmClose && (this.reason?.length || this.message?.length)) {
      return this.dialog.confirm({
        message: i18n("admin.user.confirm_cancel_penalty"),
      });
    }

    return true;
  }

  @action
  similarUsersChanged(userIds) {
    this.otherUserIds = userIds;
  }

  @action
  toggleRemoveProfileContent(event) {
    this.removeProfileContent = event.target.checked;
  }

  @action
  updateReadyToDeleteAll(flag) {
    this.readyToDeleteAll = flag;
  }

  <template>
    <DsaModeration
      @onSubmit={{this.penalizeUser}}
      @options={{if this.canPenalize @model.dsaClassification}}
      @reviewableId={{@model.reviewableId}}
      as |flow|
    >
      <DModal
        class="{{@model.penaltyType}}-user-modal --large"
        @beforeClose={{this.warnBeforeClosing}}
        @closeModal={{@closeModal}}
        @dismissable={{not this.penalizing}}
        @flash={{this.flash}}
        @title={{i18n this.modalTitle}}
      >
        <:belowHeader>
          <flow.Steps @disabled={{this.penalizing}} />
        </:belowHeader>
        <:body>
          <flow.Body>
            {{#if this.canPenalize}}
              <div class="penalty-duration-controls">
                {{#if (eq @model.penaltyType "suspend")}}
                  <DFutureDateInput
                    class="suspend-until"
                    @clearable={{false}}
                    @input={{this.penalizeUntil}}
                    @label="admin.user.suspend_duration"
                    @onChangeInput={{fn (mut this.penalizeUntil)}}
                  />
                {{else if (eq @model.penaltyType "silence")}}
                  <DFutureDateInput
                    class="silence-until"
                    @clearable={{false}}
                    @input={{this.penalizeUntil}}
                    @label="admin.user.silence_duration"
                    @onChangeInput={{fn (mut this.penalizeUntil)}}
                  />
                {{/if}}
              </div>
              {{#if (eq @model.penaltyType "suspend")}}
                <div class="penalty-reason-visibility">
                  {{#if this.siteSettings.hide_suspension_reasons}}
                    {{trustHTML
                      (i18n "admin.user.suspend_reason_hidden_label")
                    }}
                  {{else}}
                    {{trustHTML (i18n "admin.user.suspend_reason_label")}}
                  {{/if}}
                </div>
              {{else if (eq @model.penaltyType "silence")}}
                <div class="penalty-reason-visibility">
                  {{#if this.siteSettings.hide_silencing_reasons}}
                    {{trustHTML
                      (i18n "admin.user.silence_reason_hidden_label")
                    }}
                  {{else}}
                    {{trustHTML (i18n "admin.user.silence_reason_label")}}
                  {{/if}}
                </div>
              {{/if}}
              <AdminPenaltyReason
                @message={{this.message}}
                @onChangeMessage={{fn (mut this.message)}}
                @onChangeReason={{this.setReason}}
                @penaltyType={{@model.penaltyType}}
              >
                {{#if @model.canRemoveProfileContent}}
                  <label class="penalty-remove-profile-content">
                    <input
                      checked={{this.removeProfileContent}}
                      type="checkbox"
                      {{on "change" this.toggleRemoveProfileContent}}
                    />
                    {{i18n "admin.user.penalty_remove_profile_content"}}
                  </label>
                {{/if}}
              </AdminPenaltyReason>
              {{#if @model.postId}}
                <AdminPenaltyPostAction
                  @onChangePostAction={{fn (mut this.postAction)}}
                  @onChangePostEdit={{fn (mut this.postEdit)}}
                  @onDeleteAllPostsReady={{this.updateReadyToDeleteAll}}
                  @postAction={{this.postAction}}
                  @postEdit={{this.postEdit}}
                  @user={{@model.user}}
                />
              {{/if}}
              {{#if @model.user.similar_users_count}}
                <AdminPenaltySimilarUsers
                  @onUsersChanged={{this.similarUsersChanged}}
                  @penaltyType={{@model.penaltyType}}
                  @selectedUserIds={{this.otherUserIds}}
                  @user={{@model.user}}
                />
              {{/if}}
            {{else}}
              {{#if (eq @model.penaltyType "suspend")}}
                <div class="cant-suspend">{{i18n
                    "admin.user.cant_suspend"
                  }}</div>
              {{else if (eq @model.penaltyType "silence")}}
                <div class="cant-silence">{{i18n
                    "admin.user.cant_silence"
                  }}</div>
              {{/if}}
            {{/if}}
            <div class="penalty-history">{{trustHTML this.penaltyHistory}}</div>
          </flow.Body>
        </:body>
        <:footer>
          <flow.Footer
            @cancel={{this.cancelPenalty}}
            @cancelDisabled={{this.penalizing}}
            @disabled={{this.submitDisabled}}
            @isLoading={{this.penalizing}}
            @submitClass="btn-danger perform-penalize"
            @submitIcon="ban"
            @submitLabel={{i18n this.buttonLabel}}
          />
        </:footer>
      </DModal>
    </DsaModeration>
  </template>
}
