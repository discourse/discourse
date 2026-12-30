import Component from "@glimmer/component";
import CategorySelectorControl from "discourse/select-kit/components/category-selector";
import DSelectCategory from "discourse/ui-kit/select/recipes/categories/d-select-category";
import StyleguideSelectPair from "../../../../styleguide-select-pair.gjs";
import { comparisonControl, DemoSelection } from "./support.js";

const CategorySelector = comparisonControl(CategorySelectorControl);

export default class CategorySelectorPair extends Component {
  legacy = new DemoSelection([]);
  current = new DemoSelection([]);

  <template>
    <StyleguideSelectPair
      @legacyName="CategorySelector"
      @legacyValue={{this.legacy.value}}
      @name="DSelectCategory"
      @value={{this.current.value}}
    >
      <:legacy>
        <CategorySelector
          @categories={{this.legacy.value}}
          @onChange={{this.legacy.update}}
        />
      </:legacy>
      <:current>
        <DSelectCategory
          @multiple={{true}}
          @onChange={{this.current.update}}
          @value={{this.current.value}}
        />
      </:current>
    </StyleguideSelectPair>
  </template>
}
