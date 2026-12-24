import Component from "@glimmer/component";
import SelectStringList from "discourse/components/setting-field/-internals/select-string-list";
import ListSettingControl from "discourse/select-kit/components/list-setting";
import StyleguideSelectPair from "../../../../styleguide-select-pair.gjs";
import { comparisonControl, DemoSelection } from "./support.js";

const ListSetting = comparisonControl(ListSettingControl);

export default class ListSettingPair extends Component {
  legacy = new DemoSelection("jpg|png");
  current = new DemoSelection(["jpg", "png"]);

  choices = ["jpg", "png", "gif", "webp"];

  <template>
    <StyleguideSelectPair
      @legacyName="ListSetting"
      @legacyValue={{this.legacy.value}}
      @name="SelectStringList"
      @value={{this.current.value}}
    >
      <:legacy>
        <ListSetting
          @choices={{this.choices}}
          @onChange={{this.legacy.update}}
          @options={{hash allowAny=true}}
          @value={{this.legacy.value}}
        />
      </:legacy>
      <:current>
        <SelectStringList
          @allowAny={{true}}
          @choices={{this.choices}}
          @onChange={{this.current.update}}
          @values={{this.current.value}}
        />
      </:current>
    </StyleguideSelectPair>
  </template>
}
