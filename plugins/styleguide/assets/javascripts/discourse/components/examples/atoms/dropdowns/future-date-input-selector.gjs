import Component from "@glimmer/component";
import { hash } from "@ember/helper";
import { service } from "@ember/service";
import FutureDateInputSelector from "discourse/select-kit/components/future-date-input-selector";
import DFutureDateInput from "discourse/ui-kit/d-future-date-input";

export default class FutureDateInputSelectorExample extends Component {
  @service siteSettings;

  <template>
    {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
    {{#if this.siteSettings.enable_new_select_controls}}
      <DFutureDateInput
        @ariaLabel="Timeframe"
        @includeForever={{true}}
        @includeWeekend={{true}}
      />
    {{else}}
      <FutureDateInputSelector
        @includeForever={{true}}
        @includeWeekend={{true}}
        @input="2017-10-18 18:00"
        @options={{hash none="time_shortcut.select_timeframe"}}
      />
    {{/if}}
  </template>
}
