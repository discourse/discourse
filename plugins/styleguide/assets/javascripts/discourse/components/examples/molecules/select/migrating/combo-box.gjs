import Component from "@glimmer/component";
import ComboBoxControl from "discourse/select-kit/components/combo-box";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";
import StyleguideSelectPair from "../../../../styleguide-select-pair.gjs";
import { comparisonControl, DemoSelection } from "./support.js";

const ComboBox = comparisonControl(ComboBoxControl);

export default class ComboBoxPair extends Component {
  legacy = new DemoSelection("apple");
  current = new DemoSelection("apple");

  options = ["apple", "banana", "cherry", "grape"].map((id) => ({
    id,
    name: i18n(`styleguide.sections.select_comparison.fruits.${id}`),
  }));

  <template>
    <StyleguideSelectPair
      @legacyName="ComboBox"
      @legacyValue={{this.legacy.value}}
      @name="DSelect"
      @value={{this.current.value}}
    >
      <:legacy>
        <ComboBox
          @content={{this.options}}
          @onChange={{this.legacy.update}}
          @value={{this.legacy.value}}
        />
      </:legacy>
      <:current>
        <DSelect
          @onChange={{this.current.update}}
          @options={{this.options}}
          @value={{this.current.value}}
        />
      </:current>
    </StyleguideSelectPair>
  </template>
}
