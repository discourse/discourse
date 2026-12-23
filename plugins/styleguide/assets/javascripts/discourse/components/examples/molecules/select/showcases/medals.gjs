import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import dIconOrImage from "discourse/ui-kit/helpers/d-icon-or-image";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";

export default class MedalsSelectExample extends Component {
  @tracked value = 3;

  medals = [
    [1, "First ride", "flag", "bronze", 3120],
    [2, "Century", "star", "bronze", 841],
    [3, "Hill climber", "certificate", "silver", 266],
    [4, "Night rider", "moon", "silver", 158],
    [5, "Double century", "star", "gold", 37],
    [6, "Lands' end", "location-dot", "gold", 9],
  ].map(([id, name, icon, tier, awarded]) => ({
    id,
    name,
    icon,
    tier,
    awardedLabel: i18n("styleguide.sections.select.showcases.medals.awarded", {
      count: awarded,
    }),
  }));

  @action
  update(value) {
    this.value = value;
  }

  <template>
    <DSelect
      @identifier="sg-medals"
      @onChange={{this.update}}
      @options={{this.medals}}
      @value={{this.value}}
      @variant="button"
    >
      <:selection as |option|>
        <span class="select-examples__row --glyph">
          <span class="select-showcases__medal --{{option.record.tier}}">
            {{dIconOrImage option.record}}
          </span>
          {{option.label}}
        </span>
      </:selection>

      <:option as |option|>
        <span class="select-examples__row --glyph">
          <span class="select-showcases__medal --{{option.record.tier}}">
            {{dIconOrImage option.record}}
          </span>
          <span class="select-examples__primary">{{option.label}}</span>
          <span
            class="select-examples__meta"
          >{{option.record.awardedLabel}}</span>
        </span>
      </:option>
    </DSelect>
  </template>
}
