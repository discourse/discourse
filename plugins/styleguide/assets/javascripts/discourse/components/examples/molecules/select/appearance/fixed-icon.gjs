import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";
import { MOUNTAINS } from "../../../../../lib/select-fixtures.js";

export default class FixedIconSelectExample extends Component {
  @tracked value = null;

  @action
  onChange(value) {
    this.value = value;
  }

  <template>
    <DSelect
      @icon="globe"
      @identifier="sg-icon"
      @onChange={{this.onChange}}
      @options={{MOUNTAINS}}
      @texts={{hash
        placeholder=(i18n
          "styleguide.sections.select.placeholders.choose_mountain"
        )
      }}
      @value={{this.value}}
      @variant="static"
    />
  </template>
}
