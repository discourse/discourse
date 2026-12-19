import Component from "@glimmer/component";
import { cached, tracked } from "@glimmer/tracking";
import { untrack } from "@glimmer/validator";
import { action } from "@ember/object";
import didUpdate from "@ember/render-modifiers/modifiers/did-update";
import { scheduleOnce } from "@ember/runloop";
import { service } from "@ember/service";
import { isEmpty } from "@ember/utils";
import "discourse/admin/lib/setting-field-types";
import AdminConfigAreaCard from "discourse/admin/components/admin-config-area-card";
import AdminSiteSettingsChangesBanner from "discourse/admin/components/admin-site-settings-changes-banner";
import SettingValidationMessage from "discourse/admin/components/setting-validation-message";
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

function fieldName(setting) {
  return setting.setting.replace(/[.-]/g, "_");
}

function fromWire(setting, value) {
  if (setting.type === "bool") {
    return isSettingValueTrue(value);
  }
  if (setting.type === "integer") {
    return isEmpty(value) ? null : parseInt(value, 10);
  }
  return value;
}

function toWire(setting, value) {
  if (setting.type === "bool") {
    return isSettingValueTrue(value) ? "true" : "false";
  }
  if (setting.type === "integer") {
    return isEmpty(value) ? "" : String(Math.trunc(value));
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
 * @param {string[]} names - the settings to show, in order
 * @param {{ heading: string, settings: string[] }[]} [groups] - cards by
 *   translation key; settings not in a group go in a last card without a title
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

  dependencyNotice = (setting) => {
    if (
      !setting.depends_on?.length ||
      setting.depends_behavior === "hidden" ||
      this.adminSiteSettingStore.dependenciesSatisfied(setting)
    ) {
      return;
    }
    const values = Object.keys(setting.depends_on_values ?? {}).length > 0;
    return i18n(
      values
        ? "admin.site_settings.depends_on_values_notice"
        : "admin.site_settings.depends_on_notice",
      {
        count: setting.depends_on.length,
        dependencyLinks: setting.depends_on
          .map(
            (name, index) => setting.depends_on_humanized_names?.[index] ?? name
          )
          .join(", "),
      }
    );
  };

  constructor() {
    super(...arguments);
    this.load();
  }

  @cached
  get byField() {
    return new Map(this.settings.map((s) => [fieldName(s), s]));
  }

  @cached
  get cards() {
    const byName = new Map(this.settings.map((s) => [s.setting, s]));
    const pick = (names) =>
      names.filter((name) => byName.has(name)).map((name) => byName.get(name));
    const grouped = (this.args.groups ?? []).map((group) => ({
      heading: group.heading,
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
    try {
      const result = await ajax("/admin/config/site_settings.json", {
        data: { filter_names: this.args.names },
      });
      const settings = result.site_settings.map((s) => SiteSetting.create(s));
      this.adminSiteSettingStore.register(settings);
      this.settings = settings;
    } catch (error) {
      popupAjaxError(error);
    }
  }

  @action
  registerApi(api) {
    this.formApi = api;
  }

  @action
  onSet(name, value) {
    const setting = this.byField.get(name);
    const wireValue = toWire(setting, value);
    if (setting.type === "integer" && wireValue === "") {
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
        {{didUpdate this.syncDrafts this.pendingValues}}
        as |form|
      >
        {{#each this.cards as |card|}}
          <AdminConfigAreaCard
            class="admin-settings-form__card"
            @heading={{card.heading}}
          >
            <:content>
              {{#each card.settings as |setting|}}
                {{#if (this.isShown setting)}}
                  <SettingDefinitionField
                    @definition={{setting.definition}}
                    @form={{form}}
                    @format={{formatFor setting}}
                    @labelFormat={{labelFormatFor setting}}
                    @name={{fieldName setting}}
                    @showOptional={{false}}
                  >
                    {{#let (this.dependencyNotice setting) as |notice|}}
                      {{#if notice}}
                        <p class="admin-settings-form__depends-on">
                          {{dIcon "link"}}
                          {{notice}}
                        </p>
                      {{/if}}
                    {{/let}}
                    {{#if setting.validationMessage}}
                      <SettingValidationMessage
                        @message={{setting.validationMessage}}
                      />
                    {{/if}}
                  </SettingDefinitionField>
                {{/if}}
              {{/each}}
            </:content>
          </AdminConfigAreaCard>
        {{/each}}
      </Form>
    </DConditionalLoadingSpinner>
    <AdminSiteSettingsChangesBanner />
  </template>
}
