import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";
import {
  BIRDS,
  MOUNTAINS,
  trackingModes,
} from "../../../../../lib/select-fixtures.js";

export default class WidthsSelectExample extends Component {
  @tracked birds = ["swift", "barn-owl"];
  @tracked mode = "sidereal";
  @tracked mountain = "matterhorn";
  @tracked summit = "etna";

  modes = trackingModes();

  @action
  setBirds(value) {
    this.birds = value;
  }

  @action
  setMode(value) {
    this.mode = value;
  }

  @action
  setMountain(value) {
    this.mountain = value;
  }

  @action
  setSummit(value) {
    this.summit = value;
  }

  <template>
    <div class="select-examples__widths">
      <label>
        <span class="select-examples__pair-label">{{i18n
            "styleguide.sections.select.widths_button"
          }}</span>
        <DSelect
          @identifier="sg-width-button"
          @labelField="title"
          @onChange={{this.setMode}}
          @options={{this.modes}}
          @value={{this.mode}}
          @valueField="mode"
          @variant="button"
        />
      </label>
      <label>
        <span class="select-examples__pair-label">{{i18n
            "styleguide.sections.select.widths_typeahead"
          }}</span>
        <DSelect
          @identifier="sg-width-typeahead"
          @onChange={{this.setMountain}}
          @options={{MOUNTAINS}}
          @value={{this.mountain}}
        />
      </label>
      <label>
        <span class="select-examples__pair-label">{{i18n
            "styleguide.sections.select.widths_multiple"
          }}</span>
        <DSelect
          class="select-examples__width-max"
          @identifier="sg-width-multiple"
          @labelField="label"
          @multiple={{true}}
          @onChange={{this.setBirds}}
          @options={{BIRDS}}
          @value={{this.birds}}
          @valueField="slug"
        />
      </label>
      <label>
        <span class="select-examples__pair-label">{{i18n
            "styleguide.sections.select.widths_fixed"
          }}</span>
        <DSelect
          class="select-examples__width-medium"
          @identifier="sg-width-fixed"
          @onChange={{this.setSummit}}
          @options={{MOUNTAINS}}
          @value={{this.summit}}
        />
      </label>
    </div>
  </template>
}
