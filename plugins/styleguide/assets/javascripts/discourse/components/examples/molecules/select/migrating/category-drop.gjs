import Component from "@glimmer/component";
import { service } from "@ember/service";
import Category from "discourse/models/category";
import CategoryDropControl from "discourse/select-kit/components/category-drop";
import DSelectCategoryFilter from "discourse/ui-kit/select/recipes/categories/d-select-category-filter";
import StyleguideSelectPair from "../../../../styleguide-select-pair.gjs";
import { comparisonControl, DemoSelection } from "./support.js";

const CategoryDrop = comparisonControl(CategoryDropControl);

export default class CategoryDropPair extends Component {
  @service site;

  legacy = new DemoSelection(null);
  current = new DemoSelection(null);

  get topLevelCategories() {
    return this.site.categories.filter(
      (category) => !category.parent_category_id
    );
  }

  get legacyCategory() {
    return Category.findById(this.legacy.value);
  }

  <template>
    <StyleguideSelectPair
      @legacyName="CategoryDrop"
      @legacyValue={{this.legacy.value}}
      @name="DSelectCategoryFilter"
      @value={{this.current.value}}
    >
      <:legacy>
        <CategoryDrop
          @categories={{this.topLevelCategories}}
          @category={{this.legacyCategory}}
          @onChange={{this.legacy.update}}
        />
      </:legacy>
      <:current>
        <DSelectCategoryFilter
          @onChange={{this.current.update}}
          @value={{this.current.value}}
        />
      </:current>
    </StyleguideSelectPair>
  </template>
}
