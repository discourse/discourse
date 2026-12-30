import Component from "@glimmer/component";
import TopicChooserControl from "discourse/select-kit/components/topic-chooser";
import DSelectTopic from "discourse/ui-kit/select/recipes/topics/d-select-topic";
import StyleguideSelectPair from "../../../../styleguide-select-pair.gjs";
import { comparisonControl, DemoSelection } from "./support.js";

const TopicChooser = comparisonControl(TopicChooserControl);

export default class TopicChooserPair extends Component {
  legacy = new DemoSelection(null);
  current = new DemoSelection(null);

  get legacyContent() {
    return this.legacy.item ? [this.legacy.item] : [];
  }

  <template>
    <StyleguideSelectPair
      @legacyName="TopicChooser"
      @legacyValue={{this.legacy.value}}
      @name="DSelectTopic"
      @value={{this.current.value}}
    >
      <:legacy>
        <TopicChooser
          @content={{this.legacyContent}}
          @onChange={{this.legacy.updateWithItem}}
          @options={{hash castInteger=true}}
          @value={{this.legacy.value}}
        />
      </:legacy>
      <:current>
        <DSelectTopic
          @clearMode="button"
          @onChange={{this.current.update}}
          @value={{this.current.value}}
        />
      </:current>
    </StyleguideSelectPair>
  </template>
}
