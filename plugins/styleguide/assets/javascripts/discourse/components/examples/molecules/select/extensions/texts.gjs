import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import DSelect from "discourse/ui-kit/select/d-select";
import { MOUNTAINS } from "../../../../../lib/select-fixtures.js";

export default class TextsExtensionExample extends Component {
  @tracked value = null;

  @action
  onChange(value) {
    this.value = value;
  }

  <template>
    <DSelect
      @identifier="sg-ext-texts"
      @onChange={{this.onChange}}
      @options={{MOUNTAINS}}
      @value={{this.value}}
    />
  </template>
}
