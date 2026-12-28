import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { trustHTML } from "@ember/template";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";

const TrailBadge = <template>
  <span class="select-showcases__trail-badge">
    <span
      aria-hidden="true"
      class="select-showcases__trail-grade"
      style={{@trail.gradeStyle}}
    ></span>
    <span class="select-showcases__trail-name">{{@trail.name}}</span>
    {{#if @details}}
      <span class="select-showcases__trail-rides">{{@trail.ridesLabel}}</span>
      {{#if @trail.closed}}
        <span class="select-showcases__trail-closed">
          {{dIcon "lock"}}
          {{i18n "styleguide.sections.select.showcases.trails.closed"}}
        </span>
      {{/if}}
    {{/if}}
  </span>
</template>;

const GRADES = { green: "2E9E5B", blue: "2F80ED", red: "D64545", black: "222" };

export default class TrailsSelectExample extends Component {
  @tracked value = "riverside-loop";

  trails = [
    [
      "riverside-loop",
      "Riverside loop",
      "green",
      1842,
      "Flat gravel along the river, with two cafés on the way.",
    ],
    [
      "quarry-climb",
      "Quarry climb",
      "blue",
      963,
      "A steady climb past the old quarry, rough in the last kilometre.",
    ],
    [
      "ridge-traverse",
      "Ridge traverse",
      "red",
      412,
      "Exposed singletrack along the ridge. Windy after noon.",
    ],
    [
      "night-owl-descent",
      "Night owl descent",
      "black",
      87,
      "Steep and technical. Lights required.",
      true,
    ],
    [
      "harbour-sprint",
      "Harbour sprint",
      "green",
      2210,
      "Paved and fast, closed to cars on Sundays.",
    ],
    [
      "forest-switchbacks",
      "Forest switchbacks",
      "blue",
      655,
      "Tight switchbacks under the canopy, muddy after rain.",
    ],
  ].map(([id, name, grade, rides, description, closed = false]) => ({
    id,
    name,
    description,
    closed,
    gradeStyle: trustHTML(`--trail-grade: #${GRADES[grade]}`),
    ridesLabel: i18n("styleguide.sections.select.showcases.trails.rides", {
      count: rides,
    }),
  }));

  @action
  filter(trail, input) {
    const searchable = `${trail.name} ${trail.description}`;
    return searchable.toLowerCase().includes(input.toLowerCase());
  }

  @action
  update(value) {
    this.value = value;
  }

  <template>
    <DSelect
      @filterBy={{this.filter}}
      @identifier="sg-trails"
      @onChange={{this.update}}
      @options={{this.trails}}
      @texts={{hash
        placeholder=(i18n
          "styleguide.sections.select.showcases.trails.placeholder"
        )
      }}
      @value={{this.value}}
      @variant="button"
    >
      <:selection as |option|>
        <TrailBadge @trail={{option.record}} />
      </:selection>

      <:option as |option|>
        <span class="select-showcases__trail">
          <TrailBadge @details={{true}} @trail={{option.record}} />
          <span aria-hidden="true" class="select-showcases__trail-desc">
            {{option.record.description}}
          </span>
        </span>
      </:option>
    </DSelect>
  </template>
}
