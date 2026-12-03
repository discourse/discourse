import Component from "@glimmer/component";
import { hash } from "@ember/helper";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";
import { HOLIDAY_REGIONS } from "../lib/regions.js";

/**
 * Picks a holiday region, listed by name.
 *
 * Args:
 * - `@value`: the held region code.
 * - `@onChange`: called with the picked region code, or `null` for the none option.
 * - `@noneOption`: whether to offer "None" first, for a field that can be left without a region.
 * - `@ariaLabelledBy`: the id of the field's label; without one, the select is named "Region".
 */
export default class SelectRegion extends Component {
  regions = HOLIDAY_REGIONS.map((region) => ({
    id: region,
    name: i18n(`discourse_events.region.names.${region}`),
  })).sort((a, b) => a.name.localeCompare(b.name));

  <template>
    <DSelect
      class="timezone-input region-input"
      ...attributes
      @ariaLabelledBy={{@ariaLabelledBy}}
      @noneOption={{@noneOption}}
      @onChange={{@onChange}}
      @options={{this.regions}}
      @texts={{hash
        ariaLabel=(i18n "discourse_events.region.title")
        noneLabel=(i18n "discourse_events.region.none")
        placeholder=(i18n "discourse_events.region.select_region")
      }}
      @value={{@value}}
    />
  </template>
}
