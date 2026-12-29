import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import DSelectPeriod from "discourse/ui-kit/select/recipes/periods/d-select-period";

export default class PeriodRecipeExample extends Component {
  @tracked value = "monthly";

  @action
  change(value) {
    this.value = value;
  }

  <template>
    <DSelectPeriod @onChange={{this.change}} @value={{this.value}} />
  </template>
}
