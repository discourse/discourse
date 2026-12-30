import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import DSelectList from "discourse/ui-kit/select/d-select-list";
import { i18n } from "discourse-i18n";
import { DISCIPLINES } from "../../../../../lib/select-fixtures.js";

export default class SingleListSelectExample extends Component {
  @tracked value = 12;

  @action
  onChange(value) {
    this.value = value;
  }

  <template>
    <DSelectList
      class="select-examples__single-list"
      @iconField="icon"
      @identifier="sg-list-single"
      @multiple={{false}}
      @onChange={{this.onChange}}
      @options={{DISCIPLINES}}
      @texts={{hash
        ariaLabel=(i18n "styleguide.sections.select.list_single_label")
      }}
      @value={{this.value}}
    />
  </template>
}
