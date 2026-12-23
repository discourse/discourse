import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";
import { BIRDS } from "../../../../../lib/select-fixtures.js";

export default class KeyboardClearingSelectExample extends Component {
  @tracked value = "barn-owl";

  @action
  onChange(value) {
    this.value = value;
  }

  <template>
    <DSelect
      @clearMode="button"
      @identifier="sg-keyboard-clearing"
      @labelField="label"
      @onChange={{this.onChange}}
      @options={{BIRDS}}
      @texts={{hash
        placeholder=(i18n "styleguide.sections.select.placeholders.choose_bird")
      }}
      @value={{this.value}}
      @valueField="slug"
    />
  </template>
}
