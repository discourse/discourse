import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";

export default class SensorsSelectExample extends Component {
  @tracked value = ["speed"];

  sensors = [
    ["speed", "Speed", "sliders", true, 4],
    ["cadence", "Cadence", "rotate", true, 4],
    ["location", "Location", "location-dot", true, 1],
    ["heart-rate", "Heart rate", "heart", false, 1],
    ["power", "Power meter", "plug", false, 2],
    ["temperature", "Temperature", "temperature-three-quarters", false, 1],
  ].map(([id, name, icon, builtIn, hertz]) => ({
    id,
    name,
    icon,
    builtIn,
    rateLabel: i18n("styleguide.sections.select.showcases.sensors.rate", {
      count: hertz,
    }),
  }));

  @action
  update(value) {
    this.value = value;
  }

  <template>
    <DSelect
      @iconField="icon"
      @identifier="sg-sensors"
      @multiple={{true}}
      @onChange={{this.update}}
      @options={{this.sensors}}
      @texts={{hash
        placeholder=(i18n
          "styleguide.sections.select.showcases.sensors.placeholder"
        )
      }}
      @value={{this.value}}
    >
      <:option as |option|>
        <span class="select-examples__row --glyph">
          <span class="select-examples__primary">{{option.label}}</span>
          {{#if option.record.builtIn}}
            <span class="select-showcases__pill">
              {{i18n "styleguide.sections.select.showcases.sensors.built_in"}}
            </span>
          {{/if}}
          <span class="select-examples__meta">{{option.record.rateLabel}}</span>
        </span>
      </:option>
    </DSelect>
  </template>
}
