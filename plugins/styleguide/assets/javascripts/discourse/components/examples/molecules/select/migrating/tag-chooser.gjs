import Component from "@glimmer/component";
import TagChooserControl from "discourse/select-kit/components/tag-chooser";
import DSelectTag from "discourse/ui-kit/select/recipes/tags/d-select-tag";
import StyleguideSelectPair from "../../../../styleguide-select-pair.gjs";
import { comparisonControl, DemoSelection, initialTags } from "./support.js";

const TagChooser = comparisonControl(TagChooserControl);

export default class TagChooserPair extends Component {
  legacy = new DemoSelection(initialTags());
  current = new DemoSelection(initialTags());

  <template>
    <StyleguideSelectPair
      @legacyName="TagChooser"
      @legacyValue={{this.legacy.value}}
      @name="DSelectTag"
      @value={{this.current.value}}
    >
      <:legacy>
        <TagChooser
          @allowCreate={{false}}
          @onChange={{this.legacy.update}}
          @options={{hash maximum=5}}
          @tags={{this.legacy.value}}
        />
      </:legacy>
      <:current>
        <DSelectTag
          @allowCreate={{false}}
          @maximum={{5}}
          @multiple={{true}}
          @onChange={{this.current.update}}
          @value={{this.current.value}}
        />
      </:current>
    </StyleguideSelectPair>
  </template>
}
