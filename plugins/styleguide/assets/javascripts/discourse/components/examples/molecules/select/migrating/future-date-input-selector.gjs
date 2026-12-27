import Component from "@glimmer/component";
import { service } from "@ember/service";
import {
  extendedDefaultTimeShortcuts,
  formatTime,
} from "discourse/lib/time-shortcut";
import FutureDateInputSelectorControl from "discourse/select-kit/components/future-date-input-selector";
import DFutureDateInput from "discourse/ui-kit/d-future-date-input";
import { i18n } from "discourse-i18n";
import StyleguideSelectPair from "../../../../styleguide-select-pair.gjs";
import { comparisonControl, DemoSelection } from "./support.js";

const FutureDateInputSelector = comparisonControl(
  FutureDateInputSelectorControl
);

export default class FutureDateInputSelectorPair extends Component {
  @service currentUser;

  legacy = new DemoSelection(null);
  current = new DemoSelection(null);

  get shortcuts() {
    const timezone = this.currentUser.user_option.timezone;
    return extendedDefaultTimeShortcuts(timezone).map((shortcut) => ({
      id: shortcut.id,
      name: i18n(shortcut.label),
      time: shortcut.time,
      timeFormatted: formatTime(shortcut),
      icon: shortcut.icon,
    }));
  }

  <template>
    <StyleguideSelectPair
      @legacyName="FutureDateInputSelector"
      @legacyValue={{this.legacy.value}}
      @name="DFutureDateInput"
      @value={{this.current.value}}
    >
      <:legacy>
        <FutureDateInputSelector
          @clearable={{true}}
          @content={{this.shortcuts}}
          @onChange={{this.legacy.update}}
          @options={{hash none="time_shortcut.select_timeframe"}}
          @value={{this.legacy.value}}
        />
      </:legacy>
      <:current>
        <DFutureDateInput
          @clearable={{true}}
          @input={{this.current.value}}
          @onChangeInput={{this.current.update}}
        />
      </:current>
    </StyleguideSelectPair>
  </template>
}
