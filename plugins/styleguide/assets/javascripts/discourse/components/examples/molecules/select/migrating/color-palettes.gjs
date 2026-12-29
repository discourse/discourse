import Component from "@glimmer/component";
import { service } from "@ember/service";
import { listColorSchemes } from "discourse/lib/color-scheme-picker";
import ColorPalettesControl from "discourse/select-kit/components/color-palettes";
import DSelectColorPalette from "discourse/ui-kit/select/recipes/color-palettes/d-select-color-palette";
import StyleguideSelectPair from "../../../../styleguide-select-pair.gjs";
import { comparisonControl, DemoSelection } from "./support.js";

const ColorPalettes = comparisonControl(ColorPalettesControl);

export default class ColorPalettesPair extends Component {
  @service site;

  legacy = new DemoSelection(null);
  current = new DemoSelection(null);

  get palettes() {
    return listColorSchemes(this.site) ?? [];
  }

  <template>
    <StyleguideSelectPair
      @legacyName="ColorPalettes"
      @legacyValue={{this.legacy.value}}
      @name="DSelectColorPalette"
      @value={{this.current.value}}
    >
      <:legacy>
        <ColorPalettes
          @content={{this.palettes}}
          @onChange={{this.legacy.update}}
          @value={{this.legacy.value}}
        />
      </:legacy>
      <:current>
        <DSelectColorPalette
          @onChange={{this.current.update}}
          @palettes={{this.palettes}}
          @value={{this.current.value}}
        />
      </:current>
    </StyleguideSelectPair>
  </template>
}
