import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import DSelectGroup from "discourse/ui-kit/select/recipes/groups/d-select-group";

export default class GroupRecipeExample extends Component {
  @tracked value = [];

  @action
  change(value) {
    this.value = value;
  }

  <template>
    <DSelectGroup
      @multiple={{true}}
      @onChange={{this.change}}
      @value={{this.value}}
    />
  </template>
}
