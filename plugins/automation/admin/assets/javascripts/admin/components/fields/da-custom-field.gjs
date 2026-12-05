import { tracked } from "@glimmer/tracking";
import { hash } from "@ember/helper";
import { action } from "@ember/object";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import { service } from "@ember/service";
import { bind } from "discourse/lib/decorators";
import ComboBox from "discourse/select-kit/components/combo-box";
import DSelect from "discourse/ui-kit/select/d-select";
import BaseField from "./da-base-field.gjs";
import DAFieldDescription from "./da-field-description.gjs";
import DAFieldLabel from "./da-field-label.gjs";

export default class GroupField extends BaseField {
  @service siteSettings;
  @service store;

  @tracked allCustomFields = [];

  #userFields = this.store.findAll("user-field");

  <template>
    <section class="field group-field" {{didInsert this.loadUserFields}}>
      <div class="control-group">
        <DAFieldLabel @field={{@field}} @label={{@label}} />

        <div class="controls">
          {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
          {{#if this.siteSettings.enable_new_select_controls}}
            <DSelect
              @clearMode="never"
              @disabled={{@field.isDisabled}}
              @onChange={{this.mutValue}}
              @options={{this.allCustomFields}}
              @resolveValue={{this.findUserField}}
              @texts={{hash ariaLabel=@label}}
              @value={{@field.metadata.value}}
            />
          {{else}}
            <ComboBox
              @content={{this.allCustomFields}}
              @onChange={{this.mutValue}}
              @value={{@field.metadata.value}}
            />
          {{/if}}
          <DAFieldDescription @description={{@description}} />
        </div>
      </div>
    </section>
  </template>

  /** Names the held field while the others load. */
  @action
  async findUserField(id) {
    const fields = await this.#userFields;
    return fields.content.find((field) => field.id === Number(id));
  }

  @bind
  loadUserFields() {
    this.#userFields.then((fields) => {
      this.allCustomFields = fields.content;
    });
  }
}
