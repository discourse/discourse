import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { hash } from "@ember/helper";
import { action } from "@ember/object";
import { service } from "@ember/service";
import ListSetting from "discourse/select-kit/components/list-setting";
import DSelect from "discourse/ui-kit/select/d-select";

const CHOICES = [
  { id: "bold", name: "bold" },
  { id: "italic", name: "italic" },
  { id: "strike", name: "strike" },
  { id: "underline", name: "underline" },
];

export default class ListSettingExample extends Component {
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
        @allowCreate={{true}}
        @multiple={{true}}
        @onChange={{this.onChange}}
        @options={{CHOICES}}
        @texts={{hash ariaLabel="Formats"}}
        @value={{this.values}}
      />
    {{else}}
      <ListSetting
        @onChange={{@onChange}}
        @settingValue="bold|italic|strike|underline"
      />
    {{/if}}
  </template>
}
