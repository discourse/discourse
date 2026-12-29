/* eslint-disable ember/no-side-effects */
import Component from "@glimmer/component";
import { cached, tracked } from "@glimmer/tracking";
import { isDestroying } from "@ember/destroyable";
import { action } from "@ember/object";
import { dependentKeyCompat } from "@ember/object/compat";
import { getOwner } from "@ember/owner";
import didUpdate from "@ember/render-modifiers/modifiers/did-update";
import { LinkTo } from "@ember/routing";
import { scheduleOnce } from "@ember/runloop";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import { isEmpty } from "@ember/utils";
import "discourse/admin/lib/setting-field-types";
import SettingValidationMessage from "discourse/admin/components/setting-validation-message";
import Description from "discourse/admin/components/site-settings/description";
import JobStatus from "discourse/admin/components/site-settings/job-status";
import { settingAnchorId } from "discourse/admin/lib/setting-anchor";
import SiteSetting, {
  isSettingValueTrue,
} from "discourse/admin/models/site-setting";
import linkifySettingLinks from "discourse/admin/modifiers/linkify-setting-links";
import Form from "discourse/components/form";
import JsonSchemaEditorModal from "discourse/components/modal/json-schema-editor";
import PluginOutlet from "discourse/components/plugin-outlet";
import SettingDefinitionField from "discourse/components/setting-definition-field";
import lazyHash from "discourse/helpers/lazy-hash";
import { uniqueItemsFromArray } from "discourse/lib/array-tools";
import { bind } from "discourse/lib/decorators";
import { deepEqual } from "discourse/lib/object";
import { resolveSettingFieldType } from "discourse/lib/setting-field-registry";
import { sanitize } from "discourse/lib/text";
import { splitString } from "discourse/lib/utilities";
import DButton from "discourse/ui-kit/d-button";
import dBasePath from "discourse/ui-kit/helpers/d-base-path";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

const FORM_KIT_NAME_SEPARATORS = /[.-]/g;
const TEXT_FIELD_TYPES = ["input", "input-email", "textarea", "password"];

const SettingControls = <template>
  {{#if (or @showSave @showReset)}}
    <div class="setting-controls">
      {{#if @showSave}}
        <DButton
          class="btn-success btn-small setting-controls__ok"
          @action={{@onSave}}
          @ariaLabel="admin.settings.save"
          @icon="check"
          @isLoading={{@isLoading}}
        />
        <DButton
          class="btn-danger btn-small setting-controls__cancel"
          @action={{@onCancel}}
          @ariaLabel="admin.settings.cancel"
          @icon="xmark"
          @isLoading={{@isLoading}}
        />
      {{else}}
        <DButton
          class="btn-default btn-small undo setting-controls__undo"
          @action={{@onReset}}
          @icon="arrow-rotate-left"
          @title="admin.settings.reset"
        />
      {{/if}}
    </div>
  {{/if}}
</template>;

export default class SiteSettingComponent extends Component {
  @service modal;
  @service router;
  @service adminSiteSettingStore;
  @service siteSettingChangeTracker;
  @service messageBus;
  @service site;
  @service siteSettings;

  /** @type {"enqueued" | "completed" | null} */
  @tracked status = null;

  /** @type {string | null | undefined} */
  @tracked progress = null;
  trackChanges = true;
  linkableSetting = false;

  /** @type {{ get: (name: string) => unknown, set: (name: string, value: unknown) => Promise<void>, submit: (event?: Event) => Promise<void> } | null} */
  formApi = null;

  formKitData = {
    [this.fieldName]: this.fromWire(this.buffered.get("value")),
  };

  constructor() {
    super(...arguments);

    if (this.canSubscribeToSettingsJobs) {
      this.messageBus.subscribe(
        `/site_setting/${this.setting.setting}/process`,
        this.onMessage
      );
    }
  }

  willDestroy() {
    super.willDestroy(...arguments);

    if (this.canSubscribeToSettingsJobs) {
      this.messageBus.unsubscribe(
        `/site_setting/${this.setting.setting}/process`,
        this.onMessage
      );
    }
  }

  get canSubscribeToSettingsJobs() {
    const settingName = this.setting?.setting;

    return (
      settingName?.includes("default_categories") ||
      settingName?.includes("default_tags")
    );
  }

  get settingAnchorId() {
    return settingAnchorId(this.setting.setting);
  }

  get settingLinkHref() {
    return `#${encodeURIComponent(this.settingAnchorId)}`;
  }

  get settingLinkLabel() {
    return i18n("admin.customize.theme.setting_link_label", {
      name: this.settingName,
    });
  }

  get defaultTheme() {
    return this.site.user_themes.find((theme) => theme.default);
  }

  @dependentKeyCompat
  get buffered() {
    return this.setting.buffered;
  }

  get siteSettingComponent() {
    return getOwner(this).resolveRegistration("component:site-setting");
  }

  get overridden() {
    return this.settingIsOverridden(this.setting);
  }

  get groupedOverridden() {
    return [this.setting, ...this.inlineDependentSettings].some((setting) =>
      this.settingIsOverridden(setting)
    );
  }

  get displayDescription() {
    return this.type !== "bool";
  }

  get formInlineDescription() {
    return this.displayDescription ? null : this.setting.description;
  }

  get showThemeSiteSettingWarning() {
    return this.setting.themeable;
  }

  get showUpcomingChangeDefaultWarning() {
    return this.setting.upcoming_change_default_override_metadata;
  }

  get showDependsOnNotice() {
    // Inline dependents only appear under their parent once it is satisfied.
    return !this.args.inline && this.setting.depends_on?.length > 0;
  }

  get dependsOnNoticeText() {
    const path = dBasePath();
    const upcomingChanges = this.siteSettings.currentUserUpcomingChanges ?? {};
    const links = this.setting.depends_on
      .map((name, index) => {
        const label = sanitize(
          this.setting.depends_on_humanized_names?.[index] ||
            name.replaceAll("_", " ")
        );
        const encodedName = encodeURIComponent(name);
        const destination = Object.hasOwn(upcomingChanges, name)
          ? `/admin/config/upcoming-changes?changeNamesFilter=${encodedName}`
          : `/admin/site_settings/category/all_results?filter=${encodedName}`;
        return `<a href="${path}${destination}">${label}</a>`;
      })
      .join(", ");
    const translationKey =
      Object.keys(this.setting.depends_on_values ?? {}).length > 0
        ? "admin.site_settings.depends_on_values_notice"
        : "admin.site_settings.depends_on_notice";

    return trustHTML(
      i18n(translationKey, {
        count: this.setting.depends_on.length,
        dependencyLinks: links,
      })
    );
  }

  get themeSiteSettingWarningText() {
    return trustHTML(
      i18n("admin.theme_site_settings.site_setting_warning", {
        basePath: dBasePath,
        defaultThemeName: sanitize(this.defaultTheme.name),
        defaultThemeId: this.defaultTheme.theme_id,
      })
    );
  }

  get upcomingChangeDefaultWarningText() {
    // We only want to show the changed value for basic setting
    // types otherwise the warning might get too long (e.g. strings)
    // or hard to represent (e.g. upload, tag group list etc.)
    if (
      [
        "icon",
        "enum",
        "email",
        "username",
        "bool",
        "integer",
        "float",
      ].includes(this.setting.type)
    ) {
      return trustHTML(
        i18n("admin.upcoming_changes.default_warning", {
          basePath: dBasePath,
          changeNamesFilter:
            this.setting.upcoming_change_default_override_metadata
              .change_setting_name,
          oldDefaultValue:
            this.setting.upcoming_change_default_override_metadata.old_default,
          newDefaultValue:
            this.setting.upcoming_change_default_override_metadata.new_default,
        })
      );
    }

    return trustHTML(
      i18n("admin.upcoming_changes.default_warning_short", {
        basePath: dBasePath,
        changeNamesFilter:
          this.setting.upcoming_change_default_override_metadata
            .change_setting_name,
      })
    );
  }

  get dirty() {
    return this.settingIsDirty(this.setting);
  }

  get groupedDirty() {
    return this.dirtySettings.length > 0;
  }

  get dirtySettings() {
    return [this.setting, ...this.inlineDependentSettings].filter((setting) =>
      this.settingIsDirty(setting)
    );
  }

  get preview() {
    const setting = this.setting;
    const value = this.buffered.get("value");
    const preview = setting.preview;
    if (preview) {
      const escapedValue = preview.replace(/\{\{value\}\}/g, value);
      return trustHTML(`<div class="preview">${escapedValue}</div>`);
    }
    return null;
  }

  get typeClass() {
    const { type } = resolveSettingFieldType(this.definition);

    return TEXT_FIELD_TYPES.includes(type)
      ? "string"
      : this.type.replace(/_/g, "-");
  }

  get setting() {
    return this.args.setting;
  }

  get inlineDependentSettings() {
    if (this.args.inline) {
      return [];
    }

    return this.adminSiteSettingStore.inlineDependentSettings(this.setting);
  }

  get settingName() {
    return (
      this.setting.label || this.setting.humanized_name || this.setting.setting
    );
  }

  get type() {
    const setting = this.setting;
    if (setting.type === "list" && setting.list_type) {
      return `${setting.list_type}_list`;
    }
    return setting.type;
  }

  @cached
  get definition() {
    return this.setting.definition;
  }

  get fieldName() {
    return this.definition.key.replace(FORM_KIT_NAME_SEPARATORS, "_");
  }

  get useFormKitRow() {
    return (
      this.args.formKitRows &&
      !this.args.inline &&
      !this.settingEditButton &&
      !this.defaultIsAvailable
    );
  }

  get showSaveControls() {
    return this.groupedDirty && this.canUpdate && !this.args.inline;
  }

  get showResetControls() {
    return this.groupedOverridden && this.canUpdate && !this.args.inline;
  }

  get horizontalHistoryFilter() {
    if (this.setting.get("has_history") && !this.showSaveControls) {
      return this.staffLogFilter;
    }
  }

  get bufferedValues() {
    const value = this.buffered.get("value");
    return splitString(value, "|");
  }

  get defaultValues() {
    const value = this.setting?.defaultValues;
    return splitString(value, "|");
  }

  get defaultIsAvailable() {
    const defaultValues = this.defaultValues;
    const bufferedValues = this.bufferedValues;
    return (
      defaultValues.length > 0 &&
      !defaultValues.every((value) => bufferedValues.includes(value))
    );
  }

  get settingEditButton() {
    const setting = this.setting;
    if (setting.json_schema) {
      return {
        action: () => {
          this.modal.show(JsonSchemaEditorModal, {
            model: {
              updateValue: (value) => {
                this.buffered.set("value", value);
              },
              value: this.buffered.get("value"),
              settingName: setting.setting,
              jsonSchema: setting.json_schema,
            },
          });
        },
        label: "admin.site_settings.json_schema.edit",
        icon: "pencil",
      };
    } else if (setting.schema) {
      return {
        action: () => {
          this.router.transitionTo("admin.schema", setting.setting);
        },
        label: "admin.site_settings.json_schema.edit",
        icon: "pencil",
      };
    } else if (setting.objects_schema) {
      return {
        action: () => {
          this.router.transitionTo(
            "adminCustomizeThemes.show.schema",
            setting.setting
          );
        },
        label: "admin.customize.theme.edit_objects_theme_setting",
        icon: "pencil",
      };
    }
    return null;
  }

  get disableControls() {
    return [this.setting, ...this.inlineDependentSettings].some(
      (setting) => setting.isSaving
    );
  }

  get staffLogFilter() {
    return this.setting.staffLogFilter;
  }

  get isDisabled() {
    return (
      this.setting.themeable ||
      this.setting.disabled ||
      this.isDisabledByDependency
    );
  }

  get isDisabledByDependency() {
    if (this.setting.depends_behavior !== "hidden") {
      return false;
    }
    return !this.adminSiteSettingStore.dependenciesSatisfied(this.setting);
  }

  get canUpdate() {
    if (this.isDisabled) {
      return false;
    }

    if (!this.status || this.status === "completed") {
      return true;
    } else {
      return false;
    }
  }

  @action
  syncFormValue(_element, [wireValue]) {
    scheduleOnce("afterRender", this, this.applyFormValue, wireValue);
  }

  applyFormValue(wireValue) {
    const name = this.fieldName;

    if (this.toWire(this.formApi.get(name)) !== wireValue) {
      this.formApi.set(name, this.fromWire(wireValue));
    }
  }

  @bind
  async onMessage(membership) {
    this.status = membership.status;
    this.progress = membership.progress;
  }

  settingIsOverridden(setting) {
    return !this.#valuesEqual(
      setting.default,
      setting.buffered.get("value"),
      setting
    );
  }

  settingIsDirty(setting) {
    const dirty = setting.hasPendingChanges;

    if (this.trackChanges) {
      if (dirty) {
        this.siteSettingChangeTracker.add(setting);
      } else {
        this.siteSettingChangeTracker.remove(setting);
      }
    }

    return dirty;
  }

  @action
  async submit() {
    if (this.formApi) {
      await this.formApi.submit();
    } else {
      await this.update();
    }
  }

  @action
  async update() {
    const dirtySettings = this.dirtySettings;

    if (dirtySettings.length === 0 || this.disableControls) {
      return;
    }

    if (!this.siteSettingChangeTracker.validateSettings(dirtySettings)) {
      return;
    }

    const values = new Map(
      dirtySettings.map((setting) => [setting, setting.pendingValue])
    );

    dirtySettings.forEach((setting) => (setting.isSaving = true));

    try {
      for (const setting of dirtySettings.filter(
        (item) => item.requiresConfirmation
      )) {
        const confirm = await this.siteSettingChangeTracker.confirmChanges(
          setting,
          values.get(setting),
          { isCancelled: () => isDestroying(this) }
        );

        if (!confirm) {
          return;
        }
      }

      for (const setting of dirtySettings) {
        if (setting.affectsExistingUsers) {
          await this.siteSettingChangeTracker.configureBackfill(
            setting,
            values.get(setting)
          );
        }
      }

      await this.save(dirtySettings, values);
    } finally {
      dirtySettings.forEach((setting) => (setting.isSaving = false));
    }
  }

  @action
  async save(settings, values) {
    try {
      await this._save(settings, values);

      const refreshParams = {};
      settings.forEach((setting) => {
        setting.commit(values.get(setting));

        if (setting.requiresReload) {
          refreshParams[setting.setting] = setting.value;
        }
      });

      if (Object.keys(refreshParams).length > 0) {
        this.siteSettingChangeTracker.refreshPage(refreshParams);
      }
    } catch (e) {
      const json = e.jqXHR?.responseJSON;
      if (json?.errors) {
        let errorString = json.errors[0];

        if (json.html_message) {
          errorString = trustHTML(sanitize(errorString));
          settings.forEach((setting) => setting.buffered.discardChanges());
        }

        settings.forEach(
          (setting) => (setting.validationMessage = errorString)
        );
      } else {
        // eslint-disable-next-line no-console
        console.error(e);
        settings.forEach(
          (setting) => (setting.validationMessage = i18n("generic_error"))
        );
      }
    }
  }

  @action
  registerFormApi(api) {
    this.formApi = api;
  }

  @action
  onFormSet(name, value) {
    const wireValue = this.toWire(value);

    if (this.setting.type === "integer" && wireValue === "") {
      return;
    }

    this.buffered.set("value", wireValue);

    if (this.setting.validationMessage) {
      this.siteSettingChangeTracker.validateSettings([this.setting]);
    }

    if (isSettingValueTrue(wireValue)) {
      this.adminSiteSettingStore.reveal(this.setting.setting);
    }
  }

  toWire(value) {
    if (this.setting.type === "bool") {
      return isSettingValueTrue(value) ? "true" : "false";
    }

    if (this.setting.type === "integer") {
      return isEmpty(value) ? "" : String(Math.trunc(value));
    }

    return isEmpty(value) ? "" : String(value);
  }

  fromWire(value) {
    if (this.setting.type === "bool") {
      return isSettingValueTrue(value);
    }

    if (this.setting.type === "integer") {
      return isEmpty(value) ? null : parseInt(value, 10);
    }

    return value;
  }

  @action
  cancel() {
    this.dirtySettings.forEach((setting) => {
      setting.rollback();
      setting.validationMessage = null;
    });

    this.formApi?.removeErrors();
  }

  @action
  resetDefault() {
    [this.setting, ...this.inlineDependentSettings].forEach((setting) => {
      if (!this.settingIsOverridden(setting)) {
        return;
      }

      setting.buffered.set("value", setting.default);
      setting.validationMessage = null;
      if (isSettingValueTrue(setting.default)) {
        this.adminSiteSettingStore.reveal(setting.setting);
      }
    });

    this.formApi?.removeErrors();
  }

  @action
  setDefaultValues() {
    this.buffered.set(
      "value",
      uniqueItemsFromArray(this.bufferedValues.concat(this.defaultValues)).join(
        "|"
      )
    );
    this.setting.validationMessage = null;
  }

  #valuesEqual(a, b, setting = this.setting) {
    if (setting.json_schema || setting.schema || setting.objects_schema) {
      return deepEqual(a, b);
    } else {
      return a?.toString() === b?.toString();
    }
  }

  _save(settings, values) {
    if (settings.length === 1) {
      const [setting] = settings;
      return SiteSetting.update(setting.setting, values.get(setting), {
        updateExistingUsers: setting.updateExistingUsers,
      });
    }

    const params = {};
    settings.forEach((setting) => {
      params[setting.setting] = {
        value: values.get(setting),
        backfill: !!setting.updateExistingUsers,
      };
    });

    return SiteSetting.bulkUpdate(params);
  }

  <template>
    {{#if this.useFormKitRow}}
      <div
        class="row setting
          {{this.typeClass}}
          {{if this.overridden 'overridden'}}
          {{if this.isDisabled 'disabled'}}
          {{if this.isDisabledByDependency 'disabled-by-dependency'}}"
        data-setting={{this.setting.setting}}
        ...attributes
      >
        <Form
          @data={{this.formKitData}}
          @layout="horizontal"
          @onRegisterApi={{this.registerFormApi}}
          @onSet={{this.onFormSet}}
          @onSubmit={{this.update}}
          {{didUpdate this.syncFormValue this.buffered.value}}
          {{linkifySettingLinks this.setting.description}}
          as |form|
        >
          <SettingDefinitionField
            @definition={{this.definition}}
            @disabled={{this.isDisabled}}
            @form={{form}}
            @name={{this.fieldName}}
            @showOptional={{false}}
          >
            {{this.preview}}
            {{#if this.setting.validationMessage}}
              <SettingValidationMessage
                @message={{this.setting.validationMessage}}
              />
            {{/if}}
            <JobStatus @progress={{this.progress}} @status={{this.status}} />
            {{#if this.inlineDependentSettings.length}}
              <div class="inline-dependent-settings">
                {{#each this.inlineDependentSettings as |dependentSetting|}}
                  <this.siteSettingComponent
                    @inline={{true}}
                    @setting={{dependentSetting}}
                  />
                {{/each}}
              </div>
            {{/if}}
            <PluginOutlet
              @name="site-setting-after-description"
              @outletArgs={{lazyHash setting=this.setting}}
            />
            {{#if this.showThemeSiteSettingWarning}}
              <div class="setting-override-warning setting-theme-warning">
                <p class="setting-theme-warning__text">
                  {{dIcon "paintbrush"}}
                  {{this.themeSiteSettingWarningText}}
                </p>
              </div>
            {{/if}}
            {{#if this.showUpcomingChangeDefaultWarning}}
              <div
                class="setting-override-warning setting-upcoming-change-warning"
              >
                <p class="setting-upcoming-change-warning__text">
                  {{dIcon "flask"}}
                  {{this.upcomingChangeDefaultWarningText}}
                </p>
              </div>
            {{/if}}
            {{#if this.showDependsOnNotice}}
              <div class="setting-override-warning setting-depends-on-notice">
                <p class="setting-depends-on-notice__text">
                  {{dIcon "link"}}
                  {{this.dependsOnNoticeText}}
                </p>
              </div>
            {{/if}}
          </SettingDefinitionField>

          {{#if
            (or
              this.showSaveControls
              this.showResetControls
              this.horizontalHistoryFilter
            )
          }}
            <form.Actions>
              {{#if this.horizontalHistoryFilter}}
                <LinkTo
                  aria-label={{i18n "admin.settings.history"}}
                  class="btn btn-flat btn-icon no-text staff-action-log-link"
                  title={{i18n "admin.settings.history"}}
                  @query={{hash
                    filters=this.horizontalHistoryFilter
                    force_refresh=true
                  }}
                  @route="adminLogs.staffActionLogs"
                >
                  {{dIcon "clock-rotate-left"}}
                </LinkTo>
              {{/if}}
              <SettingControls
                @isLoading={{this.disableControls}}
                @onCancel={{this.cancel}}
                @onReset={{this.resetDefault}}
                @onSave={{this.submit}}
                @showReset={{this.showResetControls}}
                @showSave={{this.showSaveControls}}
              />
            </form.Actions>
          {{/if}}
        </Form>
      </div>
    {{else}}
      <div
        class="row setting
          {{this.typeClass}}
          {{if this.overridden 'overridden'}}
          {{if this.isDisabled 'disabled'}}
          {{if this.isDisabledByDependency 'disabled-by-dependency'}}
          {{if @inline 'inline-dependent-setting'}}
          {{if this.linkableSetting 'linkable'}}"
        data-setting={{this.setting.setting}}
        id={{if this.linkableSetting this.settingAnchorId}}
        ...attributes
      >
        <div class="setting-label">
          <div class="setting-label__heading">
            <h3>
              {{this.settingName}}

              {{#if this.staffLogFilter}}
                <LinkTo
                  class="staff-action-log-link"
                  title={{i18n "admin.settings.history"}}
                  @query={{hash filters=this.staffLogFilter force_refresh=true}}
                  @route="adminLogs.staffActionLogs"
                >
                  <span class="history-icon">
                    {{dIcon "clock-rotate-left"}}
                  </span>
                </LinkTo>
              {{/if}}
            </h3>

            {{#if this.linkableSetting}}
              <a
                aria-label={{this.settingLinkLabel}}
                class="setting-link"
                href={{this.settingLinkHref}}
                title={{this.settingLinkLabel}}
              >{{dIcon "link"}}</a>
            {{/if}}
          </div>

          <PluginOutlet
            @name="site-setting-after-label"
            @outletArgs={{lazyHash setting=this.setting}}
          />

          {{#if this.defaultIsAvailable}}
            <DButton
              class="btn-link"
              @action={{this.setDefaultValues}}
              @translatedLabel={{this.setting.setDefaultValuesLabel}}
            />
          {{/if}}
        </div>

        <div class="setting-value">
          {{#if this.settingEditButton}}
            <DButton
              class="btn-default setting-value-edit-button"
              @action={{this.settingEditButton.action}}
              @icon={{this.settingEditButton.icon}}
              @label={{this.settingEditButton.label}}
            />

            <Description @description={{this.setting.description}} />
            <JobStatus @progress={{this.progress}} @status={{this.status}} />
          {{else}}
            <Form
              @data={{this.formKitData}}
              @onRegisterApi={{this.registerFormApi}}
              @onSet={{this.onFormSet}}
              @onSubmit={{this.update}}
              {{didUpdate this.syncFormValue this.buffered.value}}
              {{linkifySettingLinks this.formInlineDescription}}
              as |form|
            >
              <SettingDefinitionField
                @definition={{this.definition}}
                @disabled={{this.isDisabled}}
                @form={{form}}
                @format="full"
                @name={{this.fieldName}}
                @showControlTitle={{false}}
                @showDescription={{false}}
                @showTitle={{false}}
              />
            </Form>
            {{this.preview}}
            <SettingValidationMessage
              @message={{this.setting.validationMessage}}
            />
            {{#if this.displayDescription}}
              <Description @description={{this.setting.description}} />
              <JobStatus @progress={{this.progress}} @status={{this.status}} />
            {{/if}}
            {{#if this.inlineDependentSettings.length}}
              <div class="inline-dependent-settings">
                {{#each this.inlineDependentSettings as |dependentSetting|}}
                  <this.siteSettingComponent
                    @inline={{true}}
                    @setting={{dependentSetting}}
                  />
                {{/each}}
              </div>
            {{/if}}
            <PluginOutlet
              @name="site-setting-after-description"
              @outletArgs={{lazyHash setting=this.setting}}
            />
            {{#if this.showThemeSiteSettingWarning}}
              <div class="setting-override-warning setting-theme-warning">
                <p class="setting-theme-warning__text">
                  {{dIcon "paintbrush"}}
                  {{this.themeSiteSettingWarningText}}
                </p>
              </div>
            {{/if}}
            {{#if this.showUpcomingChangeDefaultWarning}}
              <div
                class="setting-override-warning setting-upcoming-change-warning"
              >
                <p class="setting-upcoming-change-warning__text">
                  {{dIcon "flask"}}
                  {{this.upcomingChangeDefaultWarningText}}
                </p>
              </div>
            {{/if}}
            {{#if this.showDependsOnNotice}}
              <div class="setting-override-warning setting-depends-on-notice">
                <p class="setting-depends-on-notice__text">
                  {{dIcon "link"}}
                  {{this.dependsOnNoticeText}}
                </p>
              </div>
            {{/if}}
          {{/if}}
        </div>

        <SettingControls
          @isLoading={{this.disableControls}}
          @onCancel={{this.cancel}}
          @onReset={{this.resetDefault}}
          @onSave={{this.submit}}
          @showReset={{this.showResetControls}}
          @showSave={{this.showSaveControls}}
        />
      </div>
    {{/if}}
  </template>
}
