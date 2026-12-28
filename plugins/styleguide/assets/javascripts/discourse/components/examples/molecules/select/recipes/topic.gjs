import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import DSelectTopic from "discourse/ui-kit/select/recipes/topics/d-select-topic";

export default class TopicRecipeExample extends Component {
  @tracked value = null;

  @action
  change(value) {
    this.value = value;
  }

  <template>
    <DSelectTopic @onChange={{this.change}} @value={{this.value}} />
  </template>
}
