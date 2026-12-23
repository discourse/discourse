import Component from "@glimmer/component";
import HomepageStyleSelectorControl from "discourse/select-kit/components/homepage-style-selector";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";
import StyleguideSelectPair from "../../../../styleguide-select-pair.gjs";
import { comparisonControl, DemoSelection } from "./support.js";

const HomepageStyleSelector = comparisonControl(HomepageStyleSelectorControl);

export default class HomepageStyleSelectorPair extends Component {
  legacy = new DemoSelection("latest");
  current = new DemoSelection("latest");

  styles = ["latest", "categories", "top"].map((id) => ({
    id,
    name: i18n(`filters.${id}.title`),
  }));

  <template>
    <StyleguideSelectPair
      @legacyName="HomepageStyleSelector"
      @legacyValue={{this.legacy.value}}
      @name="DSelect"
      @value={{this.current.value}}
    >
      <:legacy>
        <HomepageStyleSelector
          @content={{this.styles}}
          @onChange={{this.legacy.update}}
          @value={{this.legacy.value}}
        />
      </:legacy>
      <:current>
        <DSelect
          @onChange={{this.current.update}}
          @options={{this.styles}}
          @value={{this.current.value}}
        />
      </:current>
    </StyleguideSelectPair>
  </template>
}
