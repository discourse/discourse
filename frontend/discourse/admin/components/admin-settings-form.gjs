import Component from "@glimmer/component";
import { cached, tracked } from "@glimmer/tracking";
import { untrack } from "@glimmer/validator";
import { action } from "@ember/object";
import didUpdate from "@ember/render-modifiers/modifiers/did-update";
import { LinkTo } from "@ember/routing";
import { scheduleOnce } from "@ember/runloop";
import { service } from "@ember/service";
import { isEmpty } from "@ember/utils";
import "discourse/admin/lib/setting-field-types";
import AdminConfigAreaCard from "discourse/admin/components/admin-config-area-card";
import AdminSiteSettingsChangesBanner from "discourse/admin/components/admin-site-settings-changes-banner";
import SettingValidationMessage from "discourse/admin/components/setting-validation-message";
import SiteSettingRow from "discourse/admin/components/site-setting";
import SiteSettingNotices from "discourse/admin/components/site-settings/notices";
import SiteSettingJobStatus from "discourse/admin/components/site-settings/setting-job-status";
import SiteSetting, {
  isSettingValueTrue,
} from "discourse/admin/models/site-setting";
import Form from "discourse/components/form";
import SettingDefinitionField from "discourse/components/setting-definition-field";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

// Short values keep a compact control; their label and help text still use
// the card's width. Numbers get room for a unit ("days").
const COMPACT = {
  integer: { format: "medium", labelFormat: "max" },
  float: { format: "medium", labelFormat: "max" },
  enum: { format: "large", labelFormat: "max" },
};
const FULL = { format: "max" };

// FormKit sizes a textarea to its content unless it's full width.
const formatFor = (setting) =>
  setting.settingSubtype === "textarea"
    ? "full"
    : (COMPACT[setting.type] ?? FULL).format;
const labelFormatFor = (setting) => COMPACT[setting.type]?.labelFormat;

// Settings edited in their own editor (a schema, JSON or objects) keep the
// settings list's row and its Edit button.
const editsElsewhere = (setting) =>
  Boolean(setting.json_schema || setting.schema || setting.objects_schema);

// As in the settings list: the theme manages themeable settings, and a
// setting can't change while a job applies it to existing records.
const isDisabled = (setting) =>
  Boolean(setting.themeable || setting.disabled || setting.jobRunning);

function fieldName(setting) {
  return setting.setting.replace(/[.-]/g, "_");
}

// Group choosers hold numeric ids; a group setting stores one id.
const groupId = (value) => (/^\d+$/.test(value) ? Number(value) : value);

export function fromWire(setting, value) {
  switch (setting.type) {
    case "bool":
      return isSettingValueTrue(value);
    case "integer":
      return isEmpty(value) ? null : parseInt(value, 10);
    case "group":
      return isEmpty(value) ? null : groupId(String(value));
    case "group_list":
      return (value ?? "").split("|").filter(Boolean).map(groupId);
    case "username":
      return value || null;
    default:
      return value;
  }
}

function toWire(setting, value) {
  if (setting.type === "bool") {
    return isSettingValueTrue(value) ? "true" : "false";
  }
  if (setting.type === "integer") {
    return isEmpty(value) ? "" : String(Math.trunc(value));
  }
  if (Array.isArray(value)) {
    return value.join("|");
  }
  return isEmpty(value) ? "" : String(value);
}

/**
 * A simple form for site settings: the settings in titled cards. Edits go
 * through the same change tracker as every settings list, so the "Save N
 * changes" banner, confirmations, backfill prompts and the leave guard apply.
 * Dependent settings follow their parents as you edit: a `hidden` one shows
 * once its parents allow it, any other says when it won't apply.
 *
 * A group can render its own fields (`component`, given `@form`, the form's
 * `@data` and its `@settings`), named after their settings; it shows every
 * setting it lists. Fields with other names aren't settings, and are left to
 * the component.
 *
 * @param {string[]} names - the settings to show, in order
 * @param {{ id: string, heading: string, description?: string,
 *   settings: string[], component?: Component, required?: string[] }[]}
 *   [groups] - cards by translation key; settings not in a group go in a last
 *   card without a title. `required` settings aren't saved while empty.
 */
export default class AdminSettingsForm extends Component {
  @service adminSiteSettingStore;
  @service siteSettingChangeTracker;

  @tracked settings = null;
  formApi = null;

  // Read on render, so dependents follow their parents' unsaved values.
  isShown = (setting) =>
    setting.depends_behavior !== "hidden" ||
    this.adminSiteSettingStore.dependenciesSatisfied(setting);

  // A setting that won't apply says which settings it depends on.
  showsDependsOn = (setting) =>
    setting.depends_on?.length > 0 &&
    setting.depends_behavior !== "hidden" &&
    !this.adminSiteSettingStore.dependenciesSatisfied(setting);

  #loading = null;

  constructor() {
    super(...arguments);
    this.load();
  }

  @cached
  get byField() {
    return new Map(this.settings.map((s) => [fieldName(s), s]));
  }

  get groups() {
    return this.args.groups ?? [];
  }

  // The shell keeps the form when the tab moves to another feature's (one
  // plugin's settings to another's), so new names load new settings.
  get namesKey() {
    return this.loadedNames.join(",");
  }

  get loadedNames() {
    const custom = this.groups.filter((g) => g.component);
    return [
      ...new Set([...this.args.names, ...custom.flatMap((g) => g.settings)]),
    ];
  }

  @cached
  get required() {
    return new Set(this.groups.flatMap((g) => g.required ?? []));
  }

  @cached
  get cards() {
    const byName = new Map(this.settings.map((s) => [s.setting, s]));
    const pick = (names) =>
      names.filter((name) => byName.has(name)).map((name) => byName.get(name));
    const grouped = this.groups.map((group) => ({
      ...group,
      settings: pick(group.settings),
    }));
    const placed = new Set(grouped.flatMap((g) => g.settings));
    const rest = pick(this.args.names).filter((s) => !placed.has(s));
    return [...grouped, { settings: rest }].filter((g) => g.settings.length);
  }

  // A new `@data` rebuilds the form (closing open choosers, dropping focus),
  // so drafts are read untracked; `applyDrafts` follows the banner instead.
  @cached
  get formData() {
    return Object.fromEntries(
      this.settings.map((s) => [
        fieldName(s),
        fromWire(
          s,
          untrack(() => s.pendingValue)
        ),
      ])
    );
  }

  // Saving or discarding from the banner changes the drafts outside the form.
  get pendingValues() {
    return this.settings.map((s) => s.buffered.get("value"));
  }

  async load() {
    const request = (this.#loading = ajax("/admin/config/site_settings.json", {
      data: { filter_names: this.loadedNames },
    }));
    try {
      const result = await request;
      if (request !== this.#loading) {
        return;
      }
      const settings = result.site_settings.map((s) => SiteSetting.create(s));
      this.adminSiteSettingStore.register(settings);
      this.settings = settings;
    } catch (error) {
      popupAjaxError(error);
    }
  }

  @action
  reload() {
    this.settings = null;
    this.load();
  }

  @action
  registerApi(api) {
    this.formApi = api;
  }

  @action
  onSet(name, value) {
    const setting = this.byField.get(name);
    if (!setting || isDisabled(setting)) {
      return;
    }
    const wireValue = toWire(setting, value);
    if (
      wireValue === "" &&
      (setting.type === "integer" || this.required.has(setting.setting))
    ) {
      return;
    }
    setting.buffered.set("value", wireValue);
    setting.validationMessage = null;
    if (setting.hasPendingChanges) {
      this.siteSettingChangeTracker.add(setting);
    } else {
      this.siteSettingChangeTracker.remove(setting);
    }
  }

  @action
  syncDrafts() {
    scheduleOnce("afterRender", this, this.applyDrafts);
  }

  applyDrafts() {
    for (const [name, setting] of this.byField) {
      if (toWire(setting, this.formApi.get(name)) !== setting.pendingValue) {
        this.formApi.set(name, fromWire(setting, setting.pendingValue));
      }
    }
  }

  <template>
    <DConditionalLoadingSpinner @condition={{if this.settings false true}}>
      <Form
        class="admin-settings-form"
        @data={{this.formData}}
        @onRegisterApi={{this.registerApi}}
        @onSet={{this.onSet}}
        @validateOn="change"
        {{didUpdate this.syncDrafts this.pendingValues}}
        {{didUpdate this.reload this.namesKey}}
        as |form data|
      >
        {{#each this.cards as |card|}}
          <AdminConfigAreaCard
            class="admin-settings-form__card"
            data-group={{card.id}}
            @description={{card.description}}
            @heading={{card.heading}}
          >
            <:content>
              {{#if card.component}}
                <card.component
                  @data={{data}}
                  @form={{form}}
                  @settings={{card.settings}}
                />
                {{#each card.settings as |setting|}}
                  {{#if setting.validationMessage}}
                    <SettingValidationMessage
                      @message={{setting.validationMessage}}
                    />
                  {{/if}}
                {{/each}}
              {{else}}
                {{#each card.settings as |setting|}}
                  {{#if (editsElsewhere setting)}}
                    <SiteSettingRow @setting={{setting}} />
                  {{else if (this.isShown setting)}}
                    <SettingDefinitionField
                      @definition={{setting.definition}}
                      @disabled={{isDisabled setting}}
                      @form={{form}}
                      @format={{formatFor setting}}
                      @labelFormat={{labelFormatFor setting}}
                      @name={{fieldName setting}}
                      @showOptional={{false}}
                    >
                      <SiteSettingNotices
                        @setting={{setting}}
                        @showDependsOn={{this.showsDependsOn setting}}
                      />
                      <SiteSettingJobStatus @setting={{setting}} />
                      {{#if setting.validationMessage}}
                        <SettingValidationMessage
                          @message={{setting.validationMessage}}
                        />
                      {{/if}}
                      {{#if setting.has_history}}
                        <LinkTo
                          class="admin-settings-form__history staff-action-log-link"
                          @query={{hash
                            filters=setting.staffLogFilter
                            force_refresh=true
                          }}
                          @route="adminLogs.staffActionLogs"
                        >
                          {{dIcon "clock-rotate-left"}}
                          {{i18n "admin.settings.history"}}
                        </LinkTo>
                      {{/if}}
                    </SettingDefinitionField>
                  {{/if}}
                {{/each}}
              {{/if}}
            </:content>
          </AdminConfigAreaCard>
        {{/each}}
      </Form>
    </DConditionalLoadingSpinner>
    <AdminSiteSettingsChangesBanner />
  </template>
}
