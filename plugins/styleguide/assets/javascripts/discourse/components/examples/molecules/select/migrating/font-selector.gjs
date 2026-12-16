import Component from "@glimmer/component";
import { MAIN_FONTS, MORE_FONTS } from "discourse/admin/lib/constants";
import FontSelectorControl from "discourse/select-kit/components/font-selector";
import DSelectFont from "discourse/ui-kit/select/recipes/fonts/d-select-font";
import StyleguideSelectPair from "../../../../styleguide-select-pair.gjs";
import { comparisonControl, DemoSelection } from "./support.js";

const FontSelector = comparisonControl(FontSelectorControl);

export default class FontSelectorPair extends Component {
  legacy = new DemoSelection("inter");
  current = new DemoSelection("inter");

  fonts = [...MAIN_FONTS, ...MORE_FONTS];

  get choices() {
    return this.fonts.map((font) => ({ id: font.key, name: font.name }));
  }

  <template>
    <StyleguideSelectPair
      @legacyName="FontSelector"
      @legacyValue={{this.legacy.value}}
      @name="DSelectFont"
      @value={{this.current.value}}
    >
      <:legacy>
        <FontSelector
          @content={{this.choices}}
          @onChange={{this.legacy.update}}
          @value={{this.legacy.value}}
        />
      </:legacy>
      <:current>
        <DSelectFont
          @fonts={{this.fonts}}
          @onChange={{this.current.update}}
          @value={{this.current.value}}
          @valueField="key"
        />
      </:current>
    </StyleguideSelectPair>
  </template>
}
