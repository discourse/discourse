import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { listColorSchemes } from "discourse/lib/color-scheme-picker";
import DSelectColorPaletteList from "discourse/ui-kit/select/recipes/color-palettes/d-select-color-palette-list";

export default class ColorPaletteListRecipeExample extends Component {
  @service site;

  @tracked value = null;

  get palettes() {
    return listColorSchemes(this.site) ?? [];
  }

  @action
  change(value) {
    this.value = value;
  }

  <template>
    <DSelectColorPaletteList
      @onChange={{this.change}}
      @palettes={{this.palettes}}
      @value={{this.value}}
    />
  </template>
}
