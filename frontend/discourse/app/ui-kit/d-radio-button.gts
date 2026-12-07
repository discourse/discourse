import Component from "@glimmer/component";
import { on } from "@ember/modifier";
import { action } from "@ember/object";

interface DRadioButtonSignature {
  Args: {
    /** Whether the button is disabled. */
    disabled?: boolean;

    /** The id of the input, for a label's `for`. */
    id?: string;

    /** The name shared by the buttons of a group. */
    name?: string;

    /** Called with `@value` when the button is clicked. */
    onChange?: (value: string) => void;

    /** The group's selected value; the button is checked when it equals `@value`. */
    selection?: string | null;

    /** The value the button selects. */
    value: string;
  };

  Element: HTMLInputElement;
}

export default class DRadioButton extends Component<DRadioButtonSignature> {
  @action
  onClick() {
    this.args.onChange?.(this.args.value);
  }

  <template>
    <input
      id={{@id}}
      ...attributes
      checked={{eq @value @selection}}
      disabled={{@disabled}}
      name={{@name}}
      type="radio"
      value={{@value}}
      {{on "click" this.onClick}}
    />
  </template>
}
