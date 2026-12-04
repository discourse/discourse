import { hash } from "@ember/helper";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { isBlank } from "@ember/utils";
import ComboBox from "discourse/select-kit/components/combo-box";
import MultiSelect from "discourse/select-kit/components/multi-select";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";
import BaseField from "./da-base-field.gjs";
import DAFieldDescription from "./da-field-description.gjs";
import DAFieldLabel from "./da-field-label.gjs";

export default class ChoicesField extends BaseField {
  @service siteSettings;

  get multiselect() {
    return !!this.args.field.extra.multiselect;
  }

  <template>
    <div class="field control-group">
      <DAFieldLabel @field={{@field}} @label={{@label}} />

      <div class="controls">
        {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
        {{#if this.siteSettings.enable_new_select_controls}}
          <DSelect
            @clearMode="button"
            @disabled={{@field.isDisabled}}
            @multiple={{this.multiselect}}
            @onChange={{if this.multiselect this.onChangeChoices this.mutValue}}
            @options={{this.replacedContent}}
            @texts={{hash ariaLabel=@label}}
            @value={{@field.metadata.value}}
          />
        {{else}}
          {{#if this.multiselect}}
            <MultiSelect
              @content={{this.replacedContent}}
              @onChange={{this.onChangeChoices}}
              @options={{hash
                allowAny=false
                clearable=true
                disabled=@field.isDisabled
              }}
              @value={{@field.metadata.value}}
            />
          {{else}}
            <ComboBox
              @content={{this.replacedContent}}
              @onChange={{this.mutValue}}
              @options={{hash
                allowAny=false
                clearable=true
                disabled=@field.isDisabled
              }}
              @value={{@field.metadata.value}}
            />
          {{/if}}
        {{/if}}

        <DAFieldDescription @description={{@description}} />
      </div>
    </div>
  </template>

  get replacedContent() {
    return (this.args.field.extra.content || []).map((r) => {
      return {
        id: r.id,
        name: r.translated_name || i18n(r.name),
      };
    });
  }

  @action
  onChangeChoices(choices) {
    if (isBlank(choices)) {
      choices = undefined;
    }

    this.mutValue(choices);
  }
}
