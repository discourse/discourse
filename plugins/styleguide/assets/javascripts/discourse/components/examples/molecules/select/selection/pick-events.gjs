import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";
import { BIRDS } from "../../../../../lib/select-fixtures.js";

export default class PickEventsSelectExample extends Component {
  @tracked deselected = [];
  @tracked selected = [];
  @tracked value = ["robin"];

  get deselectedText() {
    return this.#describe(this.deselected);
  }

  get selectedText() {
    return this.#describe(this.selected);
  }

  @action
  onChange(value) {
    this.value = value;
  }

  @action
  onDeselect(values, records) {
    this.deselected = records.map((bird) => bird.label);
  }

  @action
  onSelect(values, records) {
    this.selected = records.map((bird) => bird.label);
  }

  #describe(values) {
    return values.length
      ? values.join(", ")
      : i18n("styleguide.sections.select.pick_events_nothing");
  }

  <template>
    <DSelect
      @identifier="sg-pick-events"
      @labelField="label"
      @multiple={{true}}
      @onChange={{this.onChange}}
      @onDeselect={{this.onDeselect}}
      @onSelect={{this.onSelect}}
      @options={{BIRDS}}
      @texts={{hash
        placeholder=(i18n
          "styleguide.sections.select.placeholders.choose_birds"
        )
      }}
      @value={{this.value}}
      @valueField="slug"
    />
    <output class="styleguide-example__result">
      {{i18n
        "styleguide.sections.select.pick_events_note"
        selected=this.selectedText
        deselected=this.deselectedText
      }}
    </output>
  </template>
}
