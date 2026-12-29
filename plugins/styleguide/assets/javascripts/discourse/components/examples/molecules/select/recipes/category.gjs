import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import DSelectCategory from "discourse/ui-kit/select/recipes/categories/d-select-category";

export default class CategoryRecipeExample extends Component {
  @tracked value = null;

  @action
  change(value) {
    this.value = value;
  }

  <template>
    <DSelectCategory @onChange={{this.change}} @value={{this.value}} />
  </template>
}
