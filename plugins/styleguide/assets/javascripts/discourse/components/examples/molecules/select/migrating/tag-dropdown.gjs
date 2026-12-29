import Component from "@glimmer/component";
import TagDropdownControl from "discourse/select-kit/components/tag-dropdown";
import DSelectTag from "discourse/ui-kit/select/recipes/tags/d-select-tag";
import { i18n } from "discourse-i18n";
import StyleguideSelectPair from "../../../../styleguide-select-pair.gjs";
import { comparisonControl, DemoSelection, initialTags } from "./support.js";

const TagDropdown = comparisonControl(TagDropdownControl);

export default class TagDropdownPair extends Component {
  legacy = new DemoSelection("support");
  current = new DemoSelection("support");
  tags = initialTags();

  <template>
    <StyleguideSelectPair
      @legacyName="TagDropdown"
      @legacyValue={{this.legacy.value}}
      @name="DSelectTag"
      @value={{this.current.value}}
    >
      <:legacy>
        <TagDropdown
          @onChange={{this.legacy.update}}
          @tags={{this.tags}}
          @value={{this.legacy.value}}
        />
      </:legacy>
      <:current>
        <DSelectTag
          @emit="names"
          @excludeSynonyms={{true}}
          @ignoreRestrictions={{true}}
          @multiple={{false}}
          @onChange={{this.current.update}}
          @texts={{hash ariaLabel=(i18n "tagging.settings.select_tag")}}
          @value={{this.current.value}}
          @variant="button"
        />
      </:current>
    </StyleguideSelectPair>
  </template>
}
