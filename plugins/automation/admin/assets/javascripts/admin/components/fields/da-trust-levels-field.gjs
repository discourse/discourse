import { hash } from "@ember/helper";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { isBlank } from "@ember/utils";
import MultiSelect from "discourse/select-kit/components/multi-select";
import DSelect from "discourse/ui-kit/select/d-select";
import BaseField from "./da-base-field.gjs";
import DAFieldDescription from "./da-field-description.gjs";
import DAFieldLabel from "./da-field-label.gjs";

export default class TrustLevelsField extends BaseField {
  @service site;
  @service siteSettings;

  @action
  onChangeTrustLevels(value) {
    if (isBlank(value)) {
      value = undefined;
    }

    this.mutValue(value);
  }

  <template>
    <section class="field category-field">
      <div class="control-group">
        <DAFieldLabel @field={{@field}} @label={{@label}} />

        <div class="controls">
          {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
          {{#if this.siteSettings.enable_new_select_controls}}
            <DSelect
              @disabled={{@field.isDisabled}}
              @multiple={{true}}
              @onChange={{this.onChangeTrustLevels}}
              @options={{this.site.trustLevels}}
              @texts={{hash ariaLabel=@label}}
              @value={{@field.metadata.value}}
              @variant="static"
            />
          {{else}}
            <MultiSelect
              @content={{this.site.trustLevels}}
              @onChange={{this.onChangeTrustLevels}}
              @value={{@field.metadata.value}}
            />
          {{/if}}

          <DAFieldDescription @description={{@description}} />
        </div>
      </div>
    </section>
  </template>
}
