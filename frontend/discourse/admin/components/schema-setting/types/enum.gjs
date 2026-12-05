import Component from "@glimmer/component";
import { hash } from "@ember/helper";
import { service } from "@ember/service";
import FieldInputDescription from "discourse/admin/components/schema-setting/field-input-description";
import ComboBox from "discourse/select-kit/components/combo-box";
import DSelect from "discourse/ui-kit/select/d-select";

export default class SchemaSettingTypeEnum extends Component {
  @service siteSettings;

  get content() {
    return this.args.spec.choices.map((choice) => ({
      name: choice,
      id: choice,
    }));
  }

  <template>
    {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
    {{#if this.siteSettings.enable_new_select_controls}}
      <DSelect
        @ariaRequired={{@spec.required}}
        @clearMode={{if @spec.required "never" "button"}}
        @onChange={{@onChange}}
        @options={{this.content}}
        @texts={{hash ariaLabel=@label}}
        @value={{@value}}
      />
    {{else}}
      <ComboBox
        @content={{this.content}}
        @onChange={{@onChange}}
        @options={{hash clearable=(not @spec.required)}}
        @value={{@value}}
      />
    {{/if}}
    <FieldInputDescription @description={{@description}} />
  </template>
}
