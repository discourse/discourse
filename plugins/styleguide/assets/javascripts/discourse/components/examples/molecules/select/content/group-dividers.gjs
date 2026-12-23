import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";
import { MOUNTAINS } from "../../../../../lib/select-fixtures.js";

export default class GroupDividersSelectExample extends Component {
  @tracked divided = null;
  @tracked flat = null;

  @action
  onDividedChange(value) {
    this.divided = value;
  }

  @action
  onFlatChange(value) {
    this.flat = value;
  }

  <template>
    <div class="select-examples__pair">
      <label class="select-examples__pair-item">
        <span class="select-examples__pair-label">{{i18n
            "styleguide.sections.select.content.dividers_on"
          }}</span>
        <DSelect
          @groupBy="script"
          @identifier="sg-dividers-on"
          @onChange={{this.onDividedChange}}
          @options={{MOUNTAINS}}
          @value={{this.divided}}
        />
      </label>
      <label class="select-examples__pair-item">
        <span class="select-examples__pair-label">{{i18n
            "styleguide.sections.select.content.dividers_off"
          }}</span>
        <DSelect
          @groupBy="script"
          @groupDividers={{false}}
          @identifier="sg-dividers-off"
          @onChange={{this.onFlatChange}}
          @options={{MOUNTAINS}}
          @value={{this.flat}}
        />
      </label>
    </div>
  </template>
}
