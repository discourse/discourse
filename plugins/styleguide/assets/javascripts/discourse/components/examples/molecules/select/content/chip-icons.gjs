import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import DSelect from "discourse/ui-kit/select/d-select";
import { DISCIPLINES } from "../../../../../lib/select-fixtures.js";

export default class ChipIconsSelectExample extends Component {
  @tracked value = [1, 3];

  @action
  onChange(value) {
    this.value = value;
  }

  <template>
    <DSelect
      @iconField="icon"
      @identifier="sg-chip-icons"
      @labelField="name"
      @multiple={{true}}
      @onChange={{this.onChange}}
      @options={{DISCIPLINES}}
      @value={{this.value}}
    />
  </template>
}
