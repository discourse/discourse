import Component from "@glimmer/component";
import { hash } from "@ember/helper";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import { modifier } from "ember-modifier";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";

export const NO_VALUE_OPTION = "__NONE__";

function optionValue(value) {
  return value == null ? NO_VALUE_OPTION : String(value);
}

/** Reclaims selection after dynamic option insertion, including optgroups. */
const claimSelected = modifier((element, [selected]) => {
  if (selected) {
    element.selected = true;
  }
});

class SelectOption extends Component {
  get value() {
    return optionValue(this.args.value);
  }

  get isSelected() {
    return this.value === optionValue(this.args.selected);
  }

  <template>
    <option
      class={{dConcatClass
        "d-native-select__option"
        @optionClass
        (if this.isSelected "--selected")
      }}
      selected={{this.isSelected}}
      value={{this.value}}
      ...attributes
      {{claimSelected this.isSelected}}
    >{{yield}}</option>
  </template>
}

/** Native rendering shared by the yielded-markup and rollout fallback paths. */
export default class FKSelectNative extends Component {
  get value() {
    return optionValue(this.args.value);
  }

  @action
  handleInput(event) {
    const value = event.target.value;
    this.args.onChange(value === NO_VALUE_OPTION ? null : value);
  }

  <template>
    <select
      class="d-native-select"
      value={{this.value}}
      ...attributes
      {{on "input" this.handleInput}}
    >
      {{#if @includeNone}}
        <SelectOption @selected={{this.value}} @value={{NO_VALUE_OPTION}}>
          {{@nonePlaceholder}}
        </SelectOption>
      {{/if}}
      {{yield
        (hash
          Option=(component
            SelectOption
            selected=this.value
            optionClass="form-kit__control-option"
          )
        )
      }}
    </select>
  </template>
}
