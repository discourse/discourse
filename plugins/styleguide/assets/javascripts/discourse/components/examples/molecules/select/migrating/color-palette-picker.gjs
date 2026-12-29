import Component from "@glimmer/component";
import { service } from "@ember/service";
import { listColorSchemes } from "discourse/lib/color-scheme-picker";
import ColorPalettePickerControl from "discourse/select-kit/components/color-palette-picker";
import DSelectColorPaletteList from "discourse/ui-kit/select/recipes/color-palettes/d-select-color-palette-list";
import StyleguideSelectPair from "../../../../styleguide-select-pair.gjs";
import { comparisonControl, DemoSelection } from "./support.js";

const ColorPalettePicker = comparisonControl(ColorPalettePickerControl);

export default class ColorPalettePickerPair extends Component {
  @service site;

  legacy = new DemoSelection(null);
  current = new DemoSelection(null);

  get palettes() {
    return listColorSchemes(this.site) ?? [];
  }

  <template>
    <StyleguideSelectPair
      @legacyName="ColorPalettePicker"
      @legacyValue={{this.legacy.value}}
      @name="DSelectColorPaletteList"
      @value={{this.current.value}}
    >
      <:legacy>
        <ColorPalettePicker
          @content={{this.palettes}}
          @onChange={{this.legacy.update}}
          @value={{this.legacy.value}}
        />
      </:legacy>
      <:current>
        <DSelectColorPaletteList
          @onChange={{this.current.update}}
          @palettes={{this.palettes}}
          @value={{this.current.value}}
        />
      </:current>
    </StyleguideSelectPair>
  </template>
}
