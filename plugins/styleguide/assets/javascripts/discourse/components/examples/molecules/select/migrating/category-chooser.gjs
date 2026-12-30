import Component from "@glimmer/component";
import CategoryChooserControl from "discourse/select-kit/components/category-chooser";
import DSelectCategory from "discourse/ui-kit/select/recipes/categories/d-select-category";
import StyleguideSelectPair from "../../../../styleguide-select-pair.gjs";
import { comparisonControl, DemoSelection } from "./support.js";

const CategoryChooser = comparisonControl(CategoryChooserControl);

export default class CategoryChooserPair extends Component {
  legacy = new DemoSelection(null);
  current = new DemoSelection(null);

  <template>
    <StyleguideSelectPair
      @legacyName="CategoryChooser"
      @legacyValue={{this.legacy.value}}
      @name="DSelectCategory"
      @value={{this.current.value}}
    >
      <:legacy>
        <CategoryChooser
          @onChange={{this.legacy.update}}
          @value={{this.legacy.value}}
        />
      </:legacy>
      <:current>
        <DSelectCategory
          @emit="ids"
          @onChange={{this.current.update}}
          @permission="create"
          @value={{this.current.value}}
        />
      </:current>
    </StyleguideSelectPair>
  </template>
}
