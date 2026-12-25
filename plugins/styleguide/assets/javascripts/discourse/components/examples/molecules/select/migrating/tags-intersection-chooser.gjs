import Component from "@glimmer/component";
import TagsIntersectionChooserControl from "discourse/select-kit/components/tags-intersection-chooser";
import DSelectTagFilter from "discourse/ui-kit/select/recipes/tags/d-select-tag-filter";
import StyleguideSelectPair from "../../../../styleguide-select-pair.gjs";
import { comparisonControl, DemoSelection, initialTags } from "./support.js";

const TagsIntersectionChooser = comparisonControl(
  TagsIntersectionChooserControl
);

export default class TagsIntersectionChooserPair extends Component {
  legacy = new DemoSelection(initialTags());
  current = new DemoSelection(initialTags());

  get mainTag() {
    return this.legacy.value[0];
  }

  get additionalTags() {
    return this.legacy.value.slice(1);
  }

  <template>
    <StyleguideSelectPair
      @legacyName="TagsIntersectionChooser"
      @legacyValue={{this.legacy.value}}
      @name="DSelectTagFilter"
      @value={{this.current.value}}
    >
      <:legacy>
        <TagsIntersectionChooser
          @additionalTags={{this.additionalTags}}
          @mainTag={{this.mainTag}}
          @onChange={{this.legacy.update}}
          @options={{hash allowAny=false maximum=5}}
        />
      </:legacy>
      <:current>
        <DSelectTagFilter
          @multiple={{true}}
          @onChange={{this.current.update}}
          @value={{this.current.value}}
        />
      </:current>
    </StyleguideSelectPair>
  </template>
}
