import Component from "@glimmer/component";
import SearchAdvancedCategoryChooserControl from "discourse/select-kit/components/search-advanced-category-chooser";
import DSelectCategory from "discourse/ui-kit/select/recipes/categories/d-select-category";
import { i18n } from "discourse-i18n";
import StyleguideSelectPair from "../../../../styleguide-select-pair.gjs";
import { comparisonControl, DemoSelection } from "./support.js";

const SearchAdvancedCategoryChooser = comparisonControl(
  SearchAdvancedCategoryChooserControl
);

export default class SearchAdvancedCategoryChooserPair extends Component {
  legacy = new DemoSelection(null);
  current = new DemoSelection(null);

  <template>
    <StyleguideSelectPair
      @legacyName="SearchAdvancedCategoryChooser"
      @legacyValue={{this.legacy.value}}
      @name="DSelectCategory"
      @value={{this.current.value}}
    >
      <:legacy>
        <SearchAdvancedCategoryChooser
          @onChange={{this.legacy.update}}
          @options={{hash filterable=true}}
          @value={{this.legacy.value}}
        />
      </:legacy>
      <:current>
        <DSelectCategory
          @clearMode="button"
          @descriptions={{false}}
          @emit="ids"
          @onChange={{this.current.update}}
          @permission="see"
          @texts={{hash placeholder=(i18n "category.all")}}
          @uncategorized={{true}}
          @value={{this.current.value}}
        />
      </:current>
    </StyleguideSelectPair>
  </template>
}
