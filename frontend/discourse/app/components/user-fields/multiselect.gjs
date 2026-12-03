import { concat, fn, hash } from "@ember/helper";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import MultiSelect from "discourse/select-kit/components/multi-select";
import DInputTip from "discourse/ui-kit/d-input-tip";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";
import UserFieldBase from "./base.js";

export default class UserFieldMultiselect extends UserFieldBase {
  @service siteSettings;

  <template>
    <label
      class="control-label alt-placeholder"
      for={{concat "user-" this.elementId}}
      id={{concat "user-" this.elementId "-label"}}
    >
      {{this.field.name}}
      {{~#unless this.field.required}}
        {{i18n "user_fields.optional"}}{{/unless~}}
    </label>

    <div class="controls">
      {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
      {{#if this.siteSettings.enable_new_select_controls}}
        <DSelect
          @ariaLabelledBy={{concat "user-" this.elementId "-label"}}
          @clearMode={{if this.field.required "keyboard" "button"}}
          @createUnresolvedRecord={{this.createUnresolvedRecord}}
          @id={{concat "user-" this.elementId}}
          @multiple={{true}}
          @onChange={{fn (mut this.value)}}
          @options={{this.optionRecords}}
          @texts={{hash placeholder=(i18n this.noneLabel)}}
          @value={{this.answer}}
        />
      {{else}}
        <MultiSelect
          @content={{this.field.options}}
          @id={{concat "user-" this.elementId}}
          @nameProperty={{null}}
          @onChange={{fn (mut this.value)}}
          @options={{hash none=this.noneLabel}}
          @value={{this.value}}
          @valueProperty={{null}}
        />
      {{/if}}
      {{#if this.validation.failed}}
        <DInputTip @validation={{this.validation}} />
      {{else}}
        <div class="instructions">{{trustHTML this.field.description}}</div>
      {{/if}}
    </div>
  </template>
}
