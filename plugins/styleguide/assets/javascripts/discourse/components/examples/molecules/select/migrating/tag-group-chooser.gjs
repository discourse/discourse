import Component from "@glimmer/component";
import TagGroupChooserControl from "discourse/select-kit/components/tag-group-chooser";
import DSelectTagGroup from "discourse/ui-kit/select/recipes/tags/d-select-tag-group";
import StyleguideSelectPair from "../../../../styleguide-select-pair.gjs";
import { comparisonControl, DemoSelection } from "./support.js";

const TagGroupChooser = comparisonControl(TagGroupChooserControl);

export default class TagGroupChooserPair extends Component {
  legacy = new DemoSelection(["product"]);
  current = new DemoSelection(["product"]);

  <template>
    <StyleguideSelectPair
      @legacyName="TagGroupChooser"
      @legacyValue={{this.legacy.value}}
      @name="DSelectTagGroup"
      @value={{this.current.value}}
    >
      <:legacy>
        <TagGroupChooser
          @onChange={{this.legacy.update}}
          @tagGroups={{this.legacy.value}}
        />
      </:legacy>
      <:current>
        <DSelectTagGroup
          @multiple={{true}}
          @onChange={{this.current.update}}
          @value={{this.current.value}}
        />
      </:current>
    </StyleguideSelectPair>
  </template>
}
