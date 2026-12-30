import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import DSelectCategoryFilter from "discourse/ui-kit/select/recipes/categories/d-select-category-filter";

export default class CategoryFilterRecipeExample extends Component {
  @tracked value = null;

  @action
  change(value) {
    this.value = typeof value === "object" ? value : null;
  }

  <template>
    <DSelectCategoryFilter @onChange={{this.change}} @value={{this.value}} />
  </template>
}
