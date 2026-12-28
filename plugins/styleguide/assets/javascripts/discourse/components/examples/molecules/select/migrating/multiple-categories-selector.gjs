import Component from "@glimmer/component";
import MultipleCategoriesSelectorControl from "discourse/select-kit/components/multiple-categories-selector";
import DSelectCategory from "discourse/ui-kit/select/recipes/categories/d-select-category";
import StyleguideSelectPair from "../../../../styleguide-select-pair.gjs";
import { comparisonControl, DemoSelection } from "./support.js";

const MultipleCategoriesSelector = comparisonControl(
  MultipleCategoriesSelectorControl
);

export default class MultipleCategoriesSelectorPair extends Component {
  legacy = new DemoSelection([]);
  current = new DemoSelection([]);

  <template>
    <StyleguideSelectPair
      @legacyName="MultipleCategoriesSelector"
      @legacyValue={{this.legacy.value}}
      @name="DSelectCategory"
      @value={{this.current.value}}
    >
      <:legacy>
        <MultipleCategoriesSelector
          @categories={{this.legacy.value}}
          @onChange={{this.legacy.update}}
          @options={{hash maximum=5 showAncestorsInSelectedChoice=true}}
        />
      </:legacy>
      <:current>
        <DSelectCategory
          @maximum={{5}}
          @maxVisibleChips={{2}}
          @multiple={{true}}
          @onChange={{this.current.update}}
          @showAncestors={{true}}
          @value={{this.current.value}}
        />
      </:current>
    </StyleguideSelectPair>
  </template>
}
