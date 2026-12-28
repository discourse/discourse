import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import DSelectTimezone from "discourse/ui-kit/select/recipes/timezones/d-select-timezone";

export default class TimezoneRecipeExample extends Component {
  @tracked value = null;

  @action
  change(value) {
    this.value = value;
  }

  <template>
    <DSelectTimezone
      @onChange={{this.change}}
      @suggestDevice={{true}}
      @value={{this.value}}
    />
  </template>
}
