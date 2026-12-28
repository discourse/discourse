import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import DSelectTagFilter from "discourse/ui-kit/select/recipes/tags/d-select-tag-filter";

export default class TagFilterRecipeExample extends Component {
  @tracked value = null;

  @action
  change(value) {
    this.value = typeof value === "object" ? value : null;
  }

  <template>
    <DSelectTagFilter
      @onChange={{this.change}}
      @showCounts={{true}}
      @value={{this.value}}
    />
  </template>
}
