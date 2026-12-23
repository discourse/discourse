import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import DSkeleton from "discourse/ui-kit/d-skeleton";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";
import { equipmentApi } from "../../../../../lib/select-fixtures.js";

export default class EquipmentSelectExample extends Component {
  @tracked value = [201, 202, 203, 204, 205, 206, 999];

  @action
  createUnresolvedRecord(value) {
    return {
      id: value,
      code: i18n("styleguide.sections.select.showcases.equipment.retired_code"),
      name: i18n("styleguide.sections.select.showcases.equipment.retired_name"),
    };
  }

  @action
  update(value) {
    this.value = value;
  }

  <template>
    <DSelect
      @createUnresolvedRecord={{this.createUnresolvedRecord}}
      @identifier="sg-equipment"
      @labelField="code"
      @load={{equipmentApi.search}}
      @multiple={{true}}
      @onChange={{this.update}}
      @resolveValues={{equipmentApi.findMany}}
      @texts={{hash
        placeholder=(i18n
          "styleguide.sections.select.showcases.equipment.placeholder"
        )
      }}
      @value={{this.value}}
    >
      <:unresolved as |option|>
        <span class="select-examples__row --glyph">
          {{option.record.name}}
        </span>
      </:unresolved>

      <:option as |option|>
        {{#let option.record as |instrument|}}
          <span class="select-examples__row --identity">
            <span aria-hidden="true" class="select-showcases__instrument-icon">
              {{dIcon instrument.icon}}
            </span>
            <span class="select-examples__details">
              <span class="select-examples__primary">{{instrument.name}}</span>
              <span class="select-examples__secondary">
                {{instrument.code}}
                ·
                {{instrument.room}}
              </span>
            </span>
          </span>
        {{/let}}
      </:option>

      <:skeleton>
        <div class="select-examples__row --identity">
          <DSkeleton @size="2rem" @variant="circle" />
          <div class="select-examples__details">
            <DSkeleton class="select-examples__primary" @width="10rem" />
            <DSkeleton class="select-examples__secondary" @width="7rem" />
          </div>
        </div>
      </:skeleton>
    </DSelect>
  </template>
}
