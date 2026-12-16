import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";
import { OBSERVATORIES } from "../../../../../lib/select-fixtures.js";

export default class DividerSelectExample extends Component {
  @tracked value = null;

  @action
  onChange(value) {
    this.value = value;
  }

  // Splitter placement relies on OBSERVATORIES being sorted by offset; groups follow first appearance.
  <template>
    <DSelect
      @groupBy="offsetMinutes"
      @identifier="sg-divided"
      @onChange={{this.onChange}}
      @options={{OBSERVATORIES}}
      @texts={{hash
        placeholder=(i18n
          "styleguide.sections.select.content.divided_placeholder"
        )
      }}
      @value={{this.value}}
    />
  </template>
}
