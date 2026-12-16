import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";
import { FLEET } from "../../../../../lib/select-fixtures.js";

export default class MobileSelectExample extends Component {
  @tracked value = null;

  @action
  onChange(value) {
    this.value = value;
  }

  <template>
    <DSelect
      @identifier="sg-keyboard-mobile"
      @labelField="name"
      @onChange={{this.onChange}}
      @options={{FLEET}}
      @texts={{hash
        placeholder=(i18n
          "styleguide.sections.select.placeholders.find_spacecraft"
        )
      }}
      @value={{this.value}}
    />
  </template>
}
