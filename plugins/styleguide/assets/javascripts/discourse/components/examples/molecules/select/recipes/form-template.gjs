import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import DSelectFormTemplate from "discourse/ui-kit/select/recipes/form-templates/d-select-form-template";

export default class FormTemplateRecipeExample extends Component {
  @tracked value = [];

  @action
  change(value) {
    this.value = value;
  }

  <template>
    <DSelectFormTemplate
      @multiple={{true}}
      @onChange={{this.change}}
      @value={{this.value}}
    />
  </template>
}
