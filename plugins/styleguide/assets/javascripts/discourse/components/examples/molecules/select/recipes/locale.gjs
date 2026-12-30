import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import DSelectLocale from "discourse/ui-kit/select/recipes/locales/d-select-locale";

export default class LocaleRecipeExample extends Component {
  @tracked value = "en";

  @action
  change(value) {
    this.value = value;
  }

  <template>
    <DSelectLocale @onChange={{this.change}} @value={{this.value}} />
  </template>
}
