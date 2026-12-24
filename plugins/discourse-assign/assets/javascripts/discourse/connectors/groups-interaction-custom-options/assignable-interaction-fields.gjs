import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import ComboBox from "discourse/select-kit/components/combo-box";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";

export default class AssignableInteractionFields extends Component {
  @service siteSettings;

  assignableLevelOptions = [
    { name: i18n("groups.alias_levels.nobody"), value: 0 },
    { name: i18n("groups.alias_levels.only_admins"), value: 1 },
    { name: i18n("groups.alias_levels.mods_and_admins"), value: 2 },
    { name: i18n("groups.alias_levels.members_mods_and_admins"), value: 3 },
    { name: i18n("groups.alias_levels.owners_mods_and_admins"), value: 4 },
    { name: i18n("groups.alias_levels.everyone"), value: 99 },
  ];

  get assignableLevel() {
    return this.args.outletArgs.model.get("assignable_level") || 0;
  }

  @action
  onChangeAssignableLevel(level) {
    this.args.outletArgs.model.set("assignable_level", level);
    // Only the simplified group form passes its form, which then knows of the change.
    this.args.outletArgs.form?.set("assignable_level", level);
  }

  <template>
    <div class="control-group">
      <label class="control-label">
        {{i18n "discourse_assign.admin.groups.manage.interaction.assign"}}
      </label>

      <label for="visibility" id="groups-form-assignable-level-label">
        {{i18n
          "discourse_assign.admin.groups.manage.interaction.assignable_levels.title"
        }}
      </label>

      {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
      {{#if this.siteSettings.enable_new_select_controls}}
        <DSelect
          class="groups-form-assignable-level"
          @ariaLabelledBy="groups-form-assignable-level-label"
          @clearMode="never"
          @onChange={{this.onChangeAssignableLevel}}
          @options={{this.assignableLevelOptions}}
          @value={{this.assignableLevel}}
          @valueField="value"
          @variant="static"
        />
      {{else}}
        <ComboBox
          class="groups-form-assignable-level"
          @content={{this.assignableLevelOptions}}
          @name="alias"
          @onChange={{this.onChangeAssignableLevel}}
          @value={{this.assignableLevel}}
          @valueProperty="value"
        />
      {{/if}}
    </div>
  </template>
}
