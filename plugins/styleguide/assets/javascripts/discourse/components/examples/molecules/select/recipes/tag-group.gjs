import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import DSelectTagGroup from "discourse/ui-kit/select/recipes/tags/d-select-tag-group";

export default class TagGroupRecipeExample extends Component {
  @tracked value = [];

  @action
  change(value) {
    this.value = value;
  }

  <template>
    <DSelectTagGroup
      @multiple={{true}}
      @onChange={{this.change}}
      @value={{this.value}}
    />
  </template>
}
