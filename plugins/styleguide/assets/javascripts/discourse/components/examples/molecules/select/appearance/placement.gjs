import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";
import { SPACECRAFT } from "../../../../../lib/select-fixtures.js";

export default class PlacementSelectExample extends Component {
  @tracked value = null;

  @action
  onChange(value) {
    this.value = value;
  }

  <template>
    <DSelect
      @identifier="sg-placement"
      @offset={{16}}
      @onChange={{this.onChange}}
      @options={{SPACECRAFT}}
      @placement="top"
      @texts={{hash
        placeholder=(i18n
          "styleguide.sections.select.placeholders.choose_spacecraft"
        )
      }}
      @value={{this.value}}
      @variant="button"
    />
  </template>
}
