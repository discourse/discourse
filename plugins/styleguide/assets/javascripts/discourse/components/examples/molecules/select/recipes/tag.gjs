import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import DSelectTag from "discourse/ui-kit/select/recipes/tags/d-select-tag";

export default class TagRecipeExample extends Component {
  @tracked value = [];

  @action
  change(value) {
    this.value = value;
  }

  <template>
    <DSelectTag
      @multiple={{true}}
      @onChange={{this.change}}
      @value={{this.value}}
    />
  </template>
}
