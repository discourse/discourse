import { hash } from "@ember/helper";
import { service } from "@ember/service";
import MultiSelect from "discourse/select-kit/components/multi-select";
import { i18n } from "discourse-i18n";
import TypedValuesSelect from "../typed-values-select.gjs";
import BaseField from "./da-base-field.gjs";
import DAFieldDescription from "./da-field-description.gjs";
import DAFieldLabel from "./da-field-label.gjs";

export default class TextListField extends BaseField {
  @service siteSettings;

  <template>
    <section class="field text-list-field">
      <div class="control-group">
        <DAFieldLabel @field={{@field}} @label={{@label}} />

        <div class="controls">
          {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
          {{#if this.siteSettings.enable_new_select_controls}}
            <TypedValuesSelect
              @disabled={{@field.isDisabled}}
              @onChange={{this.mutValue}}
              @texts={{hash
                ariaLabel=@label
                placeholder=(i18n
                  "discourse_automation.fields.text_list.placeholder"
                )
                addMorePlaceholder=(i18n
                  "discourse_automation.fields.text_list.add_more_placeholder"
                )
                noResults=(i18n "discourse_automation.fields.text_list.empty")
              }}
              @value={{@field.metadata.value}}
            />
          {{else}}
            <MultiSelect
              @content={{@field.metadata.value}}
              @nameProperty={{null}}
              @onChange={{this.mutValue}}
              @options={{hash allowAny=true disabled=@field.isDisabled}}
              @value={{@field.metadata.value}}
              @valueProperty={{null}}
            />
          {{/if}}

          <DAFieldDescription @description={{@description}} />
        </div>
      </div>
    </section>
  </template>
}
