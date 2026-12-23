import Component from "@glimmer/component";
import { action } from "@ember/object";
import ComboBox from "discourse/select-kit/components/combo-box";
import { i18n } from "discourse-i18n";

export default class AssignableInteractionFields extends Component {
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

      <label for="visibility">
        {{i18n
          "discourse_assign.admin.groups.manage.interaction.assignable_levels.title"
        }}
      </label>

      <ComboBox
        class="groups-form-assignable-level"
        @content={{this.assignableLevelOptions}}
        @name="alias"
        @onChange={{this.onChangeAssignableLevel}}
        @value={{this.assignableLevel}}
        @valueProperty="value"
      />
    </div>
  </template>
}
