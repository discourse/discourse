import { tracked } from "@glimmer/tracking";
import { hash } from "@ember/helper";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import { service } from "@ember/service";
import { bind } from "discourse/lib/decorators";
import MultiSelect from "discourse/select-kit/components/multi-select";
import DSelect from "discourse/ui-kit/select/d-select";
import BaseField from "./da-base-field.gjs";
import DAFieldDescription from "./da-field-description.gjs";
import DAFieldLabel from "./da-field-label.gjs";

export default class GroupField extends BaseField {
  @service siteSettings;
  @service store;

  @tracked allCustomFields = [];

  /** Fields are held by name, so the held ones are known before the others load. */
  get fieldOptions() {
    return [
      ...new Set([
        ...this.allCustomFields,
        ...(this.args.field.metadata.value || []),
      ]),
    ].map((name) => ({ id: name, name }));
  }

  <template>
    <section class="field group-field" {{didInsert this.loadUserFields}}>
      <div class="control-group">
        <DAFieldLabel @field={{@field}} @label={{@label}} />

        <div class="controls">
          {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
          {{#if this.siteSettings.enable_new_select_controls}}
            <DSelect
              @disabled={{@field.isDisabled}}
              @multiple={{true}}
              @onChange={{this.mutValue}}
              @options={{this.fieldOptions}}
              @texts={{hash ariaLabel=@label}}
              @value={{@field.metadata.value}}
            />
          {{else}}
            <MultiSelect
              @content={{this.allCustomFields}}
              @nameProperty={{null}}
              @onChange={{this.mutValue}}
              @options={{hash allowAny=false disabled=@field.isDisabled}}
              @value={{@field.metadata.value}}
              @valueProperty={{null}}
            />
          {{/if}}
          <DAFieldDescription @description={{@description}} />
        </div>
      </div>
    </section>
  </template>

  @bind
  loadUserFields() {
    this.store.findAll("user-field").then((fields) => {
      this.allCustomFields = fields.content.map((field) => field.name);
    });
  }
}
