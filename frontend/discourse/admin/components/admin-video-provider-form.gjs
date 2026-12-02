import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { fn } from "@ember/helper";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AdminConfigAreaCard from "discourse/admin/components/admin-config-area-card";
import BackButton from "discourse/components/back-button";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DButton from "discourse/ui-kit/d-button";
import { i18n } from "discourse-i18n";

const RETENTION_POLICIES = [
  "keep_forever",
  "archive_after_days",
  "delete_after_days",
];

export default class AdminVideoProviderForm extends Component {
  @service router;
  @service toasts;

  @tracked name = this.args.provider?.name || "";
  @tracked adapter = this.args.provider?.adapter || "remote_transcoder";
  @tracked enabled = this.args.provider?.enabled ?? true;
  @tracked isDefault = this.args.provider?.is_default ?? false;
  @tracked
  sourceRetentionPolicy =
    this.args.provider?.source_retention_policy || "keep_forever";
  @tracked sourceRetentionDays = this.args.provider?.source_retention_days ?? 7;
  @tracked backupToStore = this.args.provider?.backup_to_store ?? false;
  @tracked config = { ...(this.args.provider?.config || {}) };
  @tracked credentials = {};
  @tracked
  monthlyEncodedMinutes =
    this.args.provider?.credit_allocation?.monthly_encoded_minutes ?? 0;
  @tracked saving = false;

  getConfigValue = (key, fallback = "") => {
    const val = this.config[key];
    return val === undefined || val === null ? fallback : val;
  };

  isCredentialConfigured = (key) => {
    return (this.args.provider?.configured_credential_keys || []).includes(key);
  };

  get isEditing() {
    return Boolean(this.args.provider?.id);
  }

  get isSeeded() {
    return Boolean(this.args.provider?.seeded);
  }

  get retentionPolicies() {
    return RETENTION_POLICIES;
  }

  get selectedAdapterMeta() {
    return (this.args.adapters || []).find((a) => a.name === this.adapter);
  }

  get isManagedProvider() {
    return this.selectedAdapterMeta?.storage_mode === "provider_managed";
  }

  get showRetentionDays() {
    return this.sourceRetentionPolicy !== "keep_forever";
  }

  @action
  updateName(event) {
    this.name = event.target.value;
  }

  @action
  updateAdapter(event) {
    this.adapter = event.target.value;
  }

  @action
  updateEnabled(event) {
    this.enabled = event.target.checked;
  }

  @action
  updateIsDefault(event) {
    this.isDefault = event.target.checked;
  }

  @action
  updateRetentionPolicy(event) {
    this.sourceRetentionPolicy = event.target.value;
  }

  @action
  updateRetentionDays(event) {
    this.sourceRetentionDays = event.target.value;
  }

  @action
  updateBackupToStore(event) {
    this.backupToStore = event.target.checked;
  }

  @action
  updateMonthlyEncodedMinutes(event) {
    this.monthlyEncodedMinutes = event.target.value;
  }

  @action
  updateConfig(key, type, event) {
    const raw = type === "boolean" ? event.target.checked : event.target.value;
    const value = type === "integer" ? Number(raw) : raw;
    this.config = { ...this.config, [key]: value };
  }

  @action
  updateCredential(key, event) {
    this.credentials = { ...this.credentials, [key]: event.target.value };
  }

  @action
  async save(event) {
    event.preventDefault();
    this.saving = true;

    const payload = {
      video_provider: {
        name: this.name,
        adapter: this.adapter,
        enabled: this.enabled,
        is_default: this.isDefault,
        source_retention_policy: this.sourceRetentionPolicy,
        source_retention_days: this.showRetentionDays
          ? Number(this.sourceRetentionDays)
          : null,
        backup_to_store: this.backupToStore,
        config: this.config,
        credentials: this.credentials,
      },
    };

    if (Number(this.monthlyEncodedMinutes) > 0) {
      payload.video_provider.credit_allocation = {
        monthly_encoded_minutes: Number(this.monthlyEncodedMinutes),
      };
    }

    try {
      if (this.isEditing) {
        await ajax(`/admin/config/video/providers/${this.args.provider.id}`, {
          type: "PUT",
          data: payload,
        });
      } else {
        await ajax("/admin/config/video/providers", {
          type: "POST",
          data: payload,
        });
      }

      this.toasts.success({
        duration: "short",
        data: { message: i18n("admin.config.video.saved") },
      });
      this.router.transitionTo("adminConfig.video.index");
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.saving = false;
    }
  }

  <template>
    <BackButton
      @label="admin.config.video.back"
      @route="adminConfig.video.index"
    />

    <AdminConfigAreaCard
      @heading={{if
        this.isEditing
        "admin.config.video.edit_provider"
        "admin.config.video.add_provider"
      }}
    >
      <:content>
        <form class="admin-video-providers__form" {{on "submit" this.save}}>
          <div class="admin-video-providers__field">
            <label for="vp-name">{{i18n "admin.config.video.form.name"}}</label>
            <input
              id="vp-name"
              required
              type="text"
              value={{this.name}}
              {{on "input" this.updateName}}
            />
          </div>

          <div class="admin-video-providers__field">
            <label for="vp-adapter">{{i18n
                "admin.config.video.form.adapter"
              }}</label>
            <select
              disabled={{this.isSeeded}}
              id="vp-adapter"
              {{on "change" this.updateAdapter}}
            >
              {{#each @adapters as |adapterOption|}}
                <option
                  selected={{eq this.adapter adapterOption.name}}
                  value={{adapterOption.name}}
                >
                  {{adapterOption.name}}
                  ({{adapterOption.storage_mode}})
                </option>
              {{/each}}
            </select>
          </div>

          <div class="admin-video-providers__field-inline">
            <label>
              <input
                checked={{this.enabled}}
                type="checkbox"
                {{on "change" this.updateEnabled}}
              />
              {{i18n "admin.config.video.form.enabled"}}
            </label>
            <label>
              <input
                checked={{this.isDefault}}
                type="checkbox"
                {{on "change" this.updateIsDefault}}
              />
              {{i18n "admin.config.video.form.is_default"}}
            </label>
          </div>

          {{#if this.selectedAdapterMeta.config_schema.length}}
            <h4>{{i18n "admin.config.video.form.provider_config"}}</h4>
            {{#each this.selectedAdapterMeta.config_schema as |field|}}
              <div class="admin-video-providers__field">
                {{#if (eq field.type "boolean")}}
                  <label>
                    <input
                      checked={{this.getConfigValue field.key field.default}}
                      type="checkbox"
                      {{on "change" (fn this.updateConfig field.key "boolean")}}
                    />
                    {{field.key}}
                  </label>
                {{else}}
                  <label>{{field.key}}</label>
                  <input
                    required={{field.required}}
                    type={{if (eq field.type "integer") "number" "text"}}
                    value={{this.getConfigValue field.key field.default}}
                    {{on "input" (fn this.updateConfig field.key field.type)}}
                  />
                {{/if}}
              </div>
            {{/each}}
          {{/if}}

          {{#unless this.isSeeded}}
            {{#if this.selectedAdapterMeta.credential_fields.length}}
              <h4>{{i18n "admin.config.video.form.credentials"}}</h4>
              {{#each this.selectedAdapterMeta.credential_fields as |cred|}}
                <div class="admin-video-providers__field">
                  <label>
                    {{cred.key}}
                    {{#if (this.isCredentialConfigured cred.key)}}
                      <span class="admin-video-providers__badge">
                        {{i18n "admin.config.video.form.configured"}}
                      </span>
                    {{/if}}
                  </label>
                  <input
                    autocomplete="off"
                    placeholder={{if
                      (this.isCredentialConfigured cred.key)
                      (i18n "admin.config.video.form.leave_blank_to_keep")
                      ""
                    }}
                    type={{if cred.secret "password" "text"}}
                    {{on "input" (fn this.updateCredential cred.key)}}
                  />
                </div>
              {{/each}}
            {{/if}}
          {{/unless}}

          <h4>{{i18n "admin.config.video.form.lifecycle"}}</h4>

          <div class="admin-video-providers__field">
            <label for="vp-retention">
              {{i18n "admin.config.video.form.source_retention_policy"}}
            </label>
            <select
              id="vp-retention"
              {{on "change" this.updateRetentionPolicy}}
            >
              {{#each this.retentionPolicies as |policy|}}
                <option
                  selected={{eq this.sourceRetentionPolicy policy}}
                  value={{policy}}
                >
                  {{policy}}
                </option>
              {{/each}}
            </select>
          </div>

          {{#if this.showRetentionDays}}
            <div class="admin-video-providers__field">
              <label for="vp-retention-days">
                {{i18n "admin.config.video.form.source_retention_days"}}
              </label>
              <input
                id="vp-retention-days"
                min="0"
                type="number"
                value={{this.sourceRetentionDays}}
                {{on "input" this.updateRetentionDays}}
              />
            </div>
          {{/if}}

          {{#if this.isManagedProvider}}
            <div class="admin-video-providers__field-inline">
              <label>
                <input
                  checked={{this.backupToStore}}
                  type="checkbox"
                  {{on "change" this.updateBackupToStore}}
                />
                {{i18n "admin.config.video.form.backup_to_store"}}
              </label>
            </div>
          {{/if}}

          <div class="admin-video-providers__field">
            <label for="vp-quota">
              {{i18n "admin.config.video.form.monthly_encoded_minutes"}}
            </label>
            <input
              id="vp-quota"
              min="0"
              type="number"
              value={{this.monthlyEncodedMinutes}}
              {{on "input" this.updateMonthlyEncodedMinutes}}
            />
          </div>

          <div class="admin-video-providers__actions">
            <DButton
              class="btn-primary admin-video-providers__save-btn"
              type="submit"
              @isLoading={{this.saving}}
              @label="save"
            />
          </div>
        </form>
      </:content>
    </AdminConfigAreaCard>
  </template>
}
