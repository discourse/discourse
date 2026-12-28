import Component from "@glimmer/component";
import MiniTagChooserControl from "discourse/select-kit/components/mini-tag-chooser";
import DSelectTag from "discourse/ui-kit/select/recipes/tags/d-select-tag";
import StyleguideSelectPair from "../../../../styleguide-select-pair.gjs";
import { comparisonControl, DemoSelection, initialTags } from "./support.js";

const MiniTagChooser = comparisonControl(MiniTagChooserControl);

export default class MiniTagChooserPair extends Component {
  legacy = new DemoSelection(initialTags());
  current = new DemoSelection(initialTags());

  <template>
    <StyleguideSelectPair
      @legacyName="MiniTagChooser"
      @legacyValue={{this.legacy.value}}
      @name="DSelectTag"
      @value={{this.current.value}}
    >
      <:legacy>
        <MiniTagChooser
          @onChange={{this.legacy.update}}
          @options={{hash allowAny=false maximum=5}}
          @value={{this.legacy.value}}
        />
      </:legacy>
      <:current>
        <DSelectTag
          @maximum={{5}}
          @multiple={{true}}
          @onChange={{this.current.update}}
          @value={{this.current.value}}
        />
      </:current>
    </StyleguideSelectPair>
  </template>
}
