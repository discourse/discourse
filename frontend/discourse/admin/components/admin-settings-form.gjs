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
import AdminFeatureSetup from "discourse/admin/components/admin-feature-setup";
import AdminLoadedContent from "discourse/admin/components/admin-loaded-content";
import AdminSettingsFormField, {
  fieldName,
  isDisabled,
} from "discourse/admin/components/admin-settings-form-field";
import AdminSiteSettingsChangesBanner from "discourse/admin/components/admin-site-settings-changes-banner";
import SettingValidationMessage from "discourse/admin/components/setting-validation-message";
import { isSettingValueTrue } from "discourse/admin/models/site-setting";
import Form from "discourse/components/form";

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
 * setting it lists, and `<@field @setting={{setting}} />` renders a setting
 * as the other cards do. Fields with other names aren't settings, and are left to
 * the component.
 *
 * @param {string[]} names - the settings to show, in order
 * @param {{ id: string, heading: string, description?: string,
 *   settings: string[], component?: Component, required?: string[] }[]}
 *   [groups] - cards by translation key; settings not in a group go in a last
 *   card without a title. `required` settings aren't saved while empty. A
 *   feature's Set up card (`setupOf`, the feature) ends with its switch.
 *
 * The block renders after the cards, in their column: more cards that aren't
 * settings (they aren't saved with them).
 */
export default class AdminSettingsForm extends Component {
  @service adminSiteSettingStore;
  @service siteSettingChangeTracker;

  @tracked settings = null;
  formApi = null;

  #loading = null;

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

  // Read on render, not in `cards`: new cards would rebuild their fields.
  @action
  isShown(card) {
    return (
      card.component ||
      card.setupOf ||
      card.settings.some((s) => !this.adminSiteSettingStore.isHidden(s))
    );
  }

  @action
  async load() {
    const request = (this.#loading = this.adminSiteSettingStore.load({
      filter_names: this.loadedNames,
    }));
    const settings = await request;
    if (request === this.#loading) {
      this.settings = settings;
    }
  }

  @action
  reload(load) {
    this.settings = null;
    load();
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
    <AdminLoadedContent @load={{this.load}} @loaded={{this.settings}} as |load|>
      <Form
        class="admin-settings-form"
        @data={{this.formData}}
        @onRegisterApi={{this.registerApi}}
        @onSet={{this.onSet}}
        @validateOn="change"
        {{didUpdate this.syncDrafts this.pendingValues}}
        {{didUpdate (fn this.reload load) this.namesKey}}
        as |form data|
      >
        {{#each this.cards as |card|}}
          {{#if (this.isShown card)}}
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
                    @field={{component
                      AdminSettingsFormField
                      form=form
                      withoutValidation=true
                    }}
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
                    <AdminSettingsFormField
                      @form={{form}}
                      @setting={{setting}}
                    />
                  {{/each}}
                {{/if}}
                {{#if card.setupOf}}
                  <AdminFeatureSetup
                    @item={{card.setupOf}}
                    @settings={{card.settings}}
                  />
                {{/if}}
              </:content>
            </AdminConfigAreaCard>
          {{/if}}
        {{/each}}
        {{yield}}
      </Form>
    </AdminLoadedContent>
    <AdminSiteSettingsChangesBanner />
  </template>
}
