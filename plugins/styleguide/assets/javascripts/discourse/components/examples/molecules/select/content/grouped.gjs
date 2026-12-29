import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";
import { MOUNTAINS, scriptLabels } from "../../../../../lib/select-fixtures.js";

export default class GroupedSelectExample extends Component {
  @tracked value = null;

  /** A letter in each script, so the header shows what its rows look like. */
  @action
  sample(key) {
    return { latin: "Aa", cyrillic: "Жж", cjk: "山", rtl: "ع א" }[key];
  }

  @action
  groupHeader(key) {
    return scriptLabels()[key] ?? key;
  }

  @action
  onChange(value) {
    this.value = value;
  }

  <template>
    <DSelect
      @groupBy="script"
      @groupHeader={{this.groupHeader}}
      @identifier="sg-grouped"
      @onChange={{this.onChange}}
      @options={{MOUNTAINS}}
      @texts={{hash
        placeholder=(i18n
          "styleguide.sections.select.content.grouped_placeholder"
        )
      }}
      @value={{this.value}}
    >
      <:groupHeader as |option config group|>
        <span class="select-examples__group-header">
          <span aria-hidden="true" class="select-examples__script-sample">
            {{this.sample group.key}}
          </span>
          {{option.label}}
        </span>
      </:groupHeader>
    </DSelect>
  </template>
}
