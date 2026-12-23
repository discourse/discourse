import Component from "@glimmer/component";
import WatchedWordsControl from "discourse/select-kit/components/watched-words";
import DSelectTag from "discourse/ui-kit/select/recipes/tags/d-select-tag";
import StyleguideSelectPair from "../../../../styleguide-select-pair.gjs";
import { comparisonControl, DemoSelection } from "./support.js";

const WatchedWords = comparisonControl(WatchedWordsControl);

export default class WatchedWordsPair extends Component {
  legacy = new DemoSelection(["spam"]);
  current = new DemoSelection(["spam"]);

  <template>
    <StyleguideSelectPair
      @legacyName="WatchedWords"
      @legacyValue={{this.legacy.value}}
      @name="DSelectTag"
      @value={{this.current.value}}
    >
      <:legacy>
        <WatchedWords
          @onChange={{this.legacy.update}}
          @value={{this.legacy.value}}
        />
      </:legacy>
      <:current>
        <DSelectTag
          @allowCreate={{true}}
          @emit="names"
          @ignoreRestrictions={{true}}
          @multiple={{true}}
          @onChange={{this.current.update}}
          @value={{this.current.value}}
        />
      </:current>
    </StyleguideSelectPair>
  </template>
}
