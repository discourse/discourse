import Component from "@glimmer/component";
import DropdownSelectBoxControl from "discourse/select-kit/components/dropdown-select-box";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";
import StyleguideSelectPair from "../../../../styleguide-select-pair.gjs";
import { comparisonControl, DemoSelection } from "./support.js";

const DropdownSelectBox = comparisonControl(DropdownSelectBoxControl);

export default class DropdownSelectBoxPair extends Component {
  legacy = new DemoSelection(null);
  current = new DemoSelection(null);

  options = ["apple", "banana", "cherry", "grape"].map((id) => ({
    id,
    name: i18n(`styleguide.sections.select_comparison.fruits.${id}`),
  }));

  <template>
    <StyleguideSelectPair
      @legacyName="DropdownSelectBox"
      @legacyValue={{this.legacy.value}}
      @name="DSelect"
      @value={{this.current.value}}
    >
      <:legacy>
        <DropdownSelectBox
          @content={{this.options}}
          @onChange={{this.legacy.update}}
          @options={{hash
            icon="bars"
            translatedNone=(i18n
              "styleguide.sections.select_comparison.actions"
            )
          }}
          @value={{this.legacy.value}}
        />
      </:legacy>
      <:current>
        <DSelect
          @onChange={{this.current.update}}
          @options={{this.options}}
          @texts={{hash
            caption=(i18n "styleguide.sections.select_comparison.actions")
          }}
          @value={{this.current.value}}
          @variant="button"
        />
      </:current>
    </StyleguideSelectPair>
  </template>
}
