import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { hash } from "@ember/helper";
import { action } from "@ember/object";
import { service } from "@ember/service";
import ListSetting from "discourse/select-kit/components/list-setting";
import DSelect from "discourse/ui-kit/select/d-select";

const CHOICES = [
  { id: "f49", color: "Pink" },
  { id: "c89", color: "Rose" },
  { id: "564897", color: "Purple" },
];

export default class ListSettingNamePropertyExample extends Component {
  @service siteSettings;

  @tracked values = CHOICES.map(({ id }) => id);

  @action
  onChange(values) {
    this.values = values;
  }

  <template>
    {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
    {{#if this.siteSettings.enable_new_select_controls}}
      <DSelect
        @labelField="color"
        @multiple={{true}}
        @onChange={{this.onChange}}
        @options={{CHOICES}}
        @texts={{hash ariaLabel="Colors"}}
        @value={{this.values}}
      />
    {{else}}
      <ListSetting
        @nameProperty="color"
        @onChange={{@onChange}}
        @settingValue="f49|c89|564897"
      />
    {{/if}}
  </template>
}
