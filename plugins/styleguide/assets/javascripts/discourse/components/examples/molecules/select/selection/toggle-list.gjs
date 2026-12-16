import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";
import { MOUNTAINS } from "../../../../../lib/select-fixtures.js";

export default class ToggleListSelectExample extends Component {
  @tracked value = ["mont-blanc", "fuji"];

  @action
  onChange(value) {
    this.value = value;
  }

  <template>
    <DSelect
      @identifier="sg-toggle"
      @multiple={{true}}
      @onChange={{this.onChange}}
      @options={{MOUNTAINS}}
      @texts={{hash
        ariaLabel=(i18n "styleguide.sections.select.toggle_label")
        placeholder=(i18n
          "styleguide.sections.select.placeholders.choose_mountains"
        )
      }}
      @value={{this.value}}
      @variant="button"
    />
  </template>
}
