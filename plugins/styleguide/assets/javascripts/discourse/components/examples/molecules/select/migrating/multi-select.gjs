import Component from "@glimmer/component";
import MultiSelectControl from "discourse/select-kit/components/multi-select";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";
import StyleguideSelectPair from "../../../../styleguide-select-pair.gjs";
import { comparisonControl, DemoSelection } from "./support.js";

const MultiSelect = comparisonControl(MultiSelectControl);

export default class MultiSelectPair extends Component {
  legacy = new DemoSelection(["apple"]);
  current = new DemoSelection(["apple"]);

  options = ["apple", "banana", "cherry", "grape"].map((id) => ({
    id,
    name: i18n(`styleguide.sections.select_comparison.fruits.${id}`),
  }));

  <template>
    <StyleguideSelectPair
      @legacyName="MultiSelect"
      @legacyValue={{this.legacy.value}}
      @name="DSelect"
      @value={{this.current.value}}
    >
      <:legacy>
        <MultiSelect
          @content={{this.options}}
          @onChange={{this.legacy.update}}
          @value={{this.legacy.value}}
        />
      </:legacy>
      <:current>
        <DSelect
          @multiple={{true}}
          @onChange={{this.current.update}}
          @options={{this.options}}
          @value={{this.current.value}}
        />
      </:current>
    </StyleguideSelectPair>
  </template>
}
