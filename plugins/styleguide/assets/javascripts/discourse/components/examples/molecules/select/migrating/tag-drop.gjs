import Component from "@glimmer/component";
import TagDropControl from "discourse/select-kit/components/tag-drop";
import DSelectTagFilter from "discourse/ui-kit/select/recipes/tags/d-select-tag-filter";
import StyleguideSelectPair from "../../../../styleguide-select-pair.gjs";
import { comparisonControl, DemoSelection } from "./support.js";

const TagDrop = comparisonControl(TagDropControl);

export default class TagDropPair extends Component {
  legacy = new DemoSelection(null);
  current = new DemoSelection(null);

  <template>
    <StyleguideSelectPair
      @legacyName="TagDrop"
      @legacyValue={{this.legacy.value}}
      @name="DSelectTagFilter"
      @value={{this.current.value}}
    >
      <:legacy>
        <TagDrop
          @onChange={{this.legacy.updateTag}}
          @tag={{this.legacy.value}}
        />
      </:legacy>
      <:current>
        <DSelectTagFilter
          @onChange={{this.current.updateFilter}}
          @value={{this.current.value}}
        />
      </:current>
    </StyleguideSelectPair>
  </template>
}
