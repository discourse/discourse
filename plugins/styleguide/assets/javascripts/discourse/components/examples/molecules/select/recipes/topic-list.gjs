import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import DSelectTopicList from "discourse/ui-kit/select/recipes/topics/d-select-topic-list";

export default class TopicListRecipeExample extends Component {
  @tracked value = null;

  @action
  change(value) {
    this.value = value;
  }

  <template>
    <DSelectTopicList
      @additionalFilters="order:latest"
      @onChange={{this.change}}
      @value={{this.value}}
    />
  </template>
}
