import { tracked } from "@glimmer/tracking";
import { hash } from "@ember/helper";
import { service } from "@ember/service";
import MultiSelect from "discourse/select-kit/components/multi-select";
import TypedValuesSelect from "../typed-values-select.gjs";
import BaseField from "./da-base-field.gjs";
import DAFieldDescription from "./da-field-description.gjs";
import DAFieldLabel from "./da-field-label.gjs";

export default class UserProfileField extends BaseField {
  @service siteSettings;

  @tracked allProfileFields = [];

  userProfileFields = [
    "bio_raw",
    "website",
    "location",
    "date_of_birth",
    "timezone",
  ];

  <template>
    <section class="field group-field">
      <div class="control-group">
        <DAFieldLabel @field={{@field}} @label={{@label}} />
        <div class="controls">
          {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
          {{#if this.siteSettings.enable_new_select_controls}}
            <TypedValuesSelect
              @disabled={{@field.isDisabled}}
              @onChange={{this.mutValue}}
              @options={{this.userProfileFields}}
              @texts={{hash ariaLabel=@label}}
              @value={{@field.metadata.value}}
            />
          {{else}}
            <MultiSelect
              @content={{this.userProfileFields}}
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
