import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { MAIN_FONTS, MORE_FONTS } from "discourse/admin/lib/constants";
import DSelectFont from "discourse/ui-kit/select/recipes/fonts/d-select-font";

const FONTS = [...MAIN_FONTS, ...MORE_FONTS];

export default class FontRecipeExample extends Component {
  @tracked value = "inter";

  @action
  change(value) {
    this.value = value;
  }

  <template>
    <DSelectFont
      @fonts={{FONTS}}
      @onChange={{this.change}}
      @value={{this.value}}
      @valueField="key"
    />
  </template>
}
