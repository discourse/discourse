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
import AdminLoadedContent from "discourse/admin/components/admin-loaded-content";
import AdminSettingsFormField, {
  fieldName,
  isDisabled,
} from "discourse/admin/components/admin-settings-form-field";
import AdminSiteSettingsChangesBanner from "discourse/admin/components/admin-site-settings-changes-banner";
import SettingValidationMessage from "discourse/admin/components/setting-validation-message";
import SiteSetting, {
  isSettingValueTrue,
} from "discourse/admin/models/site-setting";
import Form from "discourse/components/form";
import { ajax } from "discourse/lib/ajax";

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
 * changes" bar, confirmations and backfill prompts apply. A `hidden`
 * dependent setting shows once its parents' unsaved values allow it, and an
 * `inline` one follows the setting it depends on, as in the settings list.
 *
 * A group can render its own fields (`component`, given `@form`, the form's
 * `@data`, its `@settings` and `@field`), named after their settings; it
 * shows every setting it lists. Fields with other names aren't settings, and
 * are left to the component.
 *
 * @param {string[]} names - the settings to show, in order
 * @param {{ id?: string, heading: string, description?: string,
 *   settings: string[], component?: Component, required?: string[] }[]}
 *   [groups] - cards by translation key; settings not in a group go in a last
 *   card without a title. `required` settings aren't saved while empty.
 *
 * The block renders after the cards, in their column, and isn't saved with
 * them.
 */
export default class AdminSettingsForm extends Component {
  @service adminSiteSettingStore;
  @service siteSettingChangeTracker;

  @tracked settings = null;
  @tracked shownKey = null;
  formApi = null;

  #loading = null;

  @cached
  get byField() {
    return new Map(this.settings.map((s) => [fieldName(s), s]));
  }

  get groups() {
    return this.args.groups ?? [];
  }

  // The tab can keep the form when it moves to another tab's settings, so new
  // names load new settings.
  get namesKey() {
    return this.loadedNames.join(",");
  }

  get isLoaded() {
    return this.shownKey === this.namesKey;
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
    const inlineDependents = ({ setting: parent }) =>
      this.settings.filter(
        (s) =>
          s.dependent_setting_display === "inline" &&
          s.depends_on?.includes(parent)
      );
    const grouped = this.groups.map((group) => {
      const settings = pick(group.settings);
      return {
        ...group,
        settings: group.component
          ? settings
          : [...new Set(settings.flatMap((s) => [s, ...inlineDependents(s)]))],
      };
    });
    const placed = new Set(grouped.flatMap((g) => g.settings));
    const rest = pick(this.args.names).filter((s) => !placed.has(s));
    return [...grouped, { settings: rest }].filter((g) => g.settings.length);
  }

  // A new `@data` rebuilds the form (closing open choosers, dropping focus),
  // so drafts are read untracked; `applyDrafts` follows the bar instead.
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

  // Saving or discarding from the bar changes the drafts outside the form.
  get pendingValues() {
    return this.settings.map((s) => s.buffered.get("value"));
  }

  @action
  async load() {
    const { namesKey } = this;
    const request = (this.#loading = ajax("/admin/config/site_settings.json", {
      data: { filter_names: this.loadedNames },
    }));
    const result = await request;
    if (request !== this.#loading || this.isDestroying) {
      return;
    }
    const settings = result.site_settings.map((s) => SiteSetting.create(s));
    this.adminSiteSettingStore.register(settings);
    this.settings = settings;
    this.shownKey = namesKey;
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
    if (this.isDestroying || !this.formApi) {
      return;
    }
    for (const [name, setting] of this.byField) {
      if (toWire(setting, this.formApi.get(name)) !== setting.pendingValue) {
        this.formApi.set(name, fromWire(setting, setting.pendingValue));
      }
    }
  }

  <template>
    {{#each (array this.namesKey) key="@identity"}}
      <AdminLoadedContent @load={{this.load}} @loaded={{this.isLoaded}}>
        <Form
          class="admin-settings-form"
          @data={{this.formData}}
          @onRegisterApi={{this.registerApi}}
          @onSet={{this.onSet}}
          @validateOn="change"
          {{didUpdate this.syncDrafts this.pendingValues}}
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
              </:content>
            </AdminConfigAreaCard>
          {{/each}}
          {{yield}}
        </Form>
      </AdminLoadedContent>
    {{/each}}
    <AdminSiteSettingsChangesBanner />
  </template>
}
