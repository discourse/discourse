import Component from "@glimmer/component";
import { cached, tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { isEmpty } from "@ember/utils";
import AdminConfigAreaCard from "discourse/admin/components/admin-config-area-card";
import SiteSetting, {
  isSettingValueTrue,
} from "discourse/admin/models/site-setting";
import SettingDefinitionField from "discourse/components/setting-definition-field";
import Form from "discourse/form-kit/components/fk/form";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import { i18n } from "discourse-i18n";

// Short values keep a compact control; their label and help text still use
// the card's width.
const COMPACT = {
  integer: { format: "small", labelFormat: "max" },
  float: { format: "small", labelFormat: "max" },
  enum: { format: "large", labelFormat: "max" },
};
const FULL = { format: "max" };

const formatFor = (setting) => (COMPACT[setting.type] ?? FULL).format;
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
 * A simple form for site settings: the settings in titled cards, one Save
 * that sends every change in one request (all or nothing).
 *
 * @param {string[]} names - the settings to show, in order
 * @param {{ heading: string, settings: string[] }[]} [groups] - cards by
 *   translation key; settings not in a group go in a last card without a title
 */
export default class AdminSettingsForm extends Component {
  @service siteSettings;
  @service toasts;

  @tracked settings = null;
  @tracked saving = false;

  constructor() {
    super(...arguments);
    this.load();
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

  @cached
  get formData() {
    return Object.fromEntries(
      this.settings.map((s) => [fieldName(s), fromWire(s, s.value)])
    );
  }

  async load() {
    try {
      const result = await ajax("/admin/config/site_settings.json", {
        data: { filter_names: this.args.names },
      });
      this.settings = result.site_settings.map((s) => SiteSetting.create(s));
    } catch (error) {
      popupAjaxError(error);
    }
  }

  @action
  async save(data) {
    const changed = this.settings.filter(
      (s) => toWire(s, data[fieldName(s)]) !== toWire(s, s.value)
    );
    if (!changed.length) {
      return;
    }

    this.saving = true;
    try {
      await SiteSetting.bulkUpdate(
        Object.fromEntries(
          changed.map((s) => [
            s.setting,
            { value: toWire(s, data[fieldName(s)]) },
          ])
        )
      );
      changed.forEach((s) => {
        s.value = toWire(s, data[fieldName(s)]);
        if (s.setting in this.siteSettings) {
          this.siteSettings[s.setting] = fromWire(s, s.value);
        }
      });
      this.toasts.success({
        duration: "short",
        data: { message: i18n("saved") },
      });
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.saving = false;
    }
  }

  <template>
    <DConditionalLoadingSpinner @condition={{if this.settings false true}}>
      <Form
        class="admin-settings-form"
        @data={{this.formData}}
        @onSubmit={{this.save}}
        as |form|
      >
        {{#each this.cards as |card|}}
          <AdminConfigAreaCard
            class="admin-settings-form__card"
            @heading={{card.heading}}
          >
            <:content>
              {{#each card.settings as |setting|}}
                <SettingDefinitionField
                  @definition={{setting.definition}}
                  @form={{form}}
                  @format={{formatFor setting}}
                  @labelFormat={{labelFormatFor setting}}
                  @name={{fieldName setting}}
                  @showOptional={{false}}
                />
              {{/each}}
            </:content>
          </AdminConfigAreaCard>
        {{/each}}
        <form.Submit @disabled={{this.saving}} @label="save" />
      </Form>
    </DConditionalLoadingSpinner>
  </template>
}
