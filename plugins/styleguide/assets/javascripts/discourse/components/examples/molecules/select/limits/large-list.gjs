import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";
import { observations } from "../../../../../lib/select-fixtures.js";

export default class LargeListSelectExample extends Component {
  @tracked value = null;

  items = observations();

  @action
  onChange(value) {
    this.value = value;
  }

  <template>
    <DSelect
      @identifier="sg-large-list"
      @onChange={{this.onChange}}
      @options={{this.items}}
      @texts={{hash
        placeholder=(i18n
          "styleguide.sections.select.placeholders.choose_observation"
        )
      }}
      @value={{this.value}}
    />
  </template>
}
