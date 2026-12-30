import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DSelect from "discourse/ui-kit/select/d-select";
import { selectOption } from "discourse/ui-kit/select/select-engine";
import { i18n } from "discourse-i18n";
import { BIRDS, delay, MOUNTAINS } from "../../../../../lib/select-fixtures.js";

export default class AsyncUpdateSelectExample extends Component {
  @tracked value = MOUNTAINS[0].id;
  @tracked birds = [];

  get options() {
    return [
      selectOption(
        {
          id: "suggest",
          name: i18n("styleguide.sections.select.async_update_suggest"),
        },
        { onSelect: this.suggest }
      ),
      selectOption(
        {
          id: "validate",
          name: i18n("styleguide.sections.select.async_update_clear"),
        },
        { onSelect: this.clearIfInvalid }
      ),
      ...MOUNTAINS,
    ];
  }

  get birdOptions() {
    return [
      selectOption(
        {
          slug: "suggest",
          label: i18n("styleguide.sections.select.async_update_suggest_birds"),
        },
        { onSelect: this.suggestBirds }
      ),
      ...BIRDS,
    ];
  }

  @action
  clearIfInvalid(_record, control) {
    this.#update(control, (scope) => scope.clear());
  }

  @action
  onChange(value) {
    this.value = value;
  }

  @action
  onBirdsChange(value) {
    this.birds = value;
  }

  @action
  suggest(_record, control) {
    this.#update(control, (scope) => scope.select(MOUNTAINS[1]));
  }

  @action
  suggestBirds(_record, control) {
    this.#update(control, (scope) => {
      scope.select(BIRDS[0]);
      scope.select(BIRDS[1]);
    });
  }

  #update(control, apply) {
    control
      .update(async (scope) => {
        control.close();
        await delay(undefined, 1500);
        apply(scope);
      })
      .catch(popupAjaxError);
  }

  <template>
    <div class="select-examples__pair">
      <div class="select-examples__pair-item">
        <DSelect
          @identifier="sg-async-update"
          @onChange={{this.onChange}}
          @options={{this.options}}
          @texts={{hash
            ariaLabel=(i18n
              "styleguide.sections.select.async_update_single_label"
            )
            placeholder=(i18n
              "styleguide.sections.select.placeholders.choose_mountain"
            )
          }}
          @value={{this.value}}
        />
      </div>
      <div class="select-examples__pair-item">
        <DSelect
          @identifier="sg-async-update-birds"
          @labelField="label"
          @multiple={{true}}
          @onChange={{this.onBirdsChange}}
          @options={{this.birdOptions}}
          @texts={{hash
            ariaLabel=(i18n
              "styleguide.sections.select.async_update_multi_label"
            )
            placeholder=(i18n
              "styleguide.sections.select.placeholders.choose_birds"
            )
          }}
          @value={{this.birds}}
          @valueField="slug"
        />
      </div>
    </div>
  </template>
}
