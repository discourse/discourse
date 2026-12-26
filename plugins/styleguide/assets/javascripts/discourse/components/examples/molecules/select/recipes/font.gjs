import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import DSelectFont from "discourse/ui-kit/select/recipes/fonts/d-select-font";
import { SAMPLE_FONTS } from "../sample-fonts.js";

export default class FontRecipeExample extends Component {
  @tracked value = "inter";

  @action
  change(value) {
    this.value = value;
  }

  <template>
    <DSelectFont
      @fonts={{SAMPLE_FONTS}}
      @onChange={{this.change}}
      @value={{this.value}}
      @valueField="key"
    />
  </template>
}
