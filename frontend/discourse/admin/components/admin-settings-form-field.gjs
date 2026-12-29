import Component from "@glimmer/component";
import { LinkTo } from "@ember/routing";
import { service } from "@ember/service";
import SettingValidationMessage from "discourse/admin/components/setting-validation-message";
import SiteSettingRow from "discourse/admin/components/site-setting";
import SiteSettingNotices from "discourse/admin/components/site-settings/notices";
import SiteSettingJobStatus from "discourse/admin/components/site-settings/setting-job-status";
import PluginOutlet from "discourse/components/plugin-outlet";
import SettingDefinitionField from "discourse/components/setting-definition-field";
import lazyHash from "discourse/helpers/lazy-hash";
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

// Locked as in the settings list. A form has no Save per setting to hide
// while a job applies the setting to existing records, so the field waits
// for it. A setting whose dependencies hide it isn't rendered at all.
export const isDisabled = (setting) => setting.locked || setting.jobRunning;

export function fieldName(setting) {
  return setting.setting.replace(/[.-]/g, "_");
}

/**
 * One setting in an AdminSettingsForm card: its field with the settings
 * list's surroundings (notices, job status, validation, history link). A
 * card's own component gets it as `@field` for the settings it doesn't
 * render itself (the card lists their validation messages after it).
 *
 * @param {SiteSetting} setting
 * @param {FormKit} form - the AdminSettingsForm's form
 * @param {boolean} [withoutValidation] - leave the validation message to the card
 */
export default class AdminSettingsFormField extends Component {
  @service adminSiteSettingStore;

  // Read on render, so dependents follow their parents' unsaved values.
  get isShown() {
    return !this.adminSiteSettingStore.isHidden(this.args.setting);
  }

  // A setting that won't apply says which settings it depends on.
  get isNotInEffect() {
    return this.adminSiteSettingStore.isNotInEffect(this.args.setting);
  }

  <template>
    {{#if (editsElsewhere @setting)}}
      <SiteSettingRow @setting={{@setting}} />
    {{else if this.isShown}}
      <SettingDefinitionField
        class={{if this.isNotInEffect "--not-in-effect"}}
        @definition={{@setting.definition}}
        @disabled={{isDisabled @setting}}
        @form={{@form}}
        @format={{formatFor @setting}}
        @labelFormat={{labelFormatFor @setting}}
        @name={{fieldName @setting}}
        @showOptional={{false}}
      >
        <PluginOutlet
          @name="site-setting-after-label"
          @outletArgs={{lazyHash setting=@setting}}
        />
        <PluginOutlet
          @name="site-setting-after-description"
          @outletArgs={{lazyHash setting=@setting}}
        />
        <SiteSettingNotices
          @setting={{@setting}}
          @showDependsOn={{this.isNotInEffect}}
        />
        <SiteSettingJobStatus @setting={{@setting}} />
        {{#if (and @setting.validationMessage (not @withoutValidation))}}
          <SettingValidationMessage @message={{@setting.validationMessage}} />
        {{/if}}
        {{#if @setting.has_history}}
          <LinkTo
            class="admin-settings-form__history staff-action-log-link"
            @query={{hash filters=@setting.staffLogFilter force_refresh=true}}
            @route="adminLogs.staffActionLogs"
          >
            {{dIcon "clock-rotate-left"}}
            {{i18n "admin.settings.history"}}
          </LinkTo>
        {{/if}}
      </SettingDefinitionField>
    {{/if}}
  </template>
}
