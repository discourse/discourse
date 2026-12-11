import Component from "@glimmer/component";
import { action } from "@ember/object";
import { trustHTML } from "@ember/template";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import ChoiceLabel from "./choice-label.gjs";

export default class FormTemplateFieldMultiSelect extends Component {
  @action
  isSelected(option) {
    return [this.args.value]
      .flat()
      .some((value) => value != null && String(value) === String(option));
  }

  <template>
    <div
      class="control-group form-template-field"
      data-field-type="multi-select"
    >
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
        class="form-template-field__multi-select"
        multiple="multiple"
        name={{@id}}
        required={{if @validations.required "required" ""}}
        {{on "input" @onChange}}
      >
        {{#if @attributes.none_label}}
          <option
            class="form-template-field__multi-select-placeholder"
            disabled
            hidden
            value=""
          >{{@attributes.none_label}}</option>
        {{/if}}
        {{#each @choices as |choice|}}
          <option
            selected={{this.isSelected choice}}
            value={{choice}}
          ><ChoiceLabel @choice={{choice}} @labels={{@choiceLabels}} /></option>
        {{/each}}
      </select>
    </div>
  </template>
}
