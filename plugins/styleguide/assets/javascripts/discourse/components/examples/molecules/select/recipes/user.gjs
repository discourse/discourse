import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import DSelectUser from "discourse/ui-kit/select/recipes/users/d-select-user";

export default class UserRecipeExample extends Component {
  @tracked value = [];

  @action
  change(value) {
    this.value = value;
  }

  <template>
    <DSelectUser
      @includeGroups="visible"
      @multiple={{true}}
      @onChange={{this.change}}
      @value={{this.value}}
    />
  </template>
}
