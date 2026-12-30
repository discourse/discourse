import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";
import { BIRDS } from "../../../../../lib/select-fixtures.js";

export default class ClearableMultipleSelectExample extends Component {
  @tracked value = ["barn-owl", "kingfisher"];

  @action
  onChange(value) {
    this.value = value;
  }

  <template>
    <DSelect
      @clearMode="button"
      @identifier="sg-clearable-multi"
      @labelField="label"
      @multiple={{true}}
      @onChange={{this.onChange}}
      @options={{BIRDS}}
      @texts={{hash
        placeholder=(i18n
          "styleguide.sections.select.placeholders.choose_birds"
        )
      }}
      @value={{this.value}}
      @valueField="slug"
    />
  </template>
}
