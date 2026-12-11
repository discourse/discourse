import { trustHTML } from "@ember/template";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import ChoiceLabel from "./choice-label.gjs";

function isSelected(choice, value) {
  return value != null && String(choice) === String(value);
}

const Dropdown = <template>
  <div class="control-group form-template-field" data-field-type="dropdown">
    {{#if @attributes.label}}
      <label class="form-template-field__label" dir="auto">
        {{@attributes.label}}
        {{#if @validations.required}}
          {{dIcon "asterisk" class="form-template-field__required-indicator"}}
        {{/if}}
      </label>
    {{/if}}

    {{#if @attributes.description}}
      <span class="form-template-field__description" dir="auto">
        {{trustHTML @attributes.description}}
      </span>
    {{/if}}

    <select
      aria-label={{@attributes.label}}
      class="form-template-field__dropdown"
      name={{@id}}
      required={{if @validations.required "required" ""}}
      {{on "input" @onChange}}
    >
      {{#if @attributes.none_label}}
        <option
          class="form-template-field__dropdown-placeholder"
          disabled
          hidden
          selected
          value
        >{{@attributes.none_label}}</option>
      {{/if}}
      {{#each @choices as |choice|}}
        <option selected={{isSelected choice @value}} value={{choice}}>
          <ChoiceLabel @choice={{choice}} @labels={{@choiceLabels}} />
        </option>
      {{/each}}
    </select>
  </div>
</template>;

export default Dropdown;
