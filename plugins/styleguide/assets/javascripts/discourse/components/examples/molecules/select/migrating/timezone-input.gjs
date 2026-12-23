import Component from "@glimmer/component";
import TimezoneInputControl from "discourse/select-kit/components/timezone-input";
import DSelectTimezone from "discourse/ui-kit/select/recipes/timezones/d-select-timezone";
import StyleguideSelectPair from "../../../../styleguide-select-pair.gjs";
import { comparisonControl, DemoSelection } from "./support.js";

const TimezoneInput = comparisonControl(TimezoneInputControl);

export default class TimezoneInputPair extends Component {
  legacy = new DemoSelection("UTC");
  current = new DemoSelection("UTC");

  <template>
    <StyleguideSelectPair
      @legacyName="TimezoneInput"
      @legacyValue={{this.legacy.value}}
      @name="DSelectTimezone"
      @value={{this.current.value}}
    >
      <:legacy>
        <TimezoneInput
          @onChange={{this.legacy.update}}
          @value={{this.legacy.value}}
        />
      </:legacy>
      <:current>
        <DSelectTimezone
          @onChange={{this.current.update}}
          @value={{this.current.value}}
        />
      </:current>
    </StyleguideSelectPair>
  </template>
}
