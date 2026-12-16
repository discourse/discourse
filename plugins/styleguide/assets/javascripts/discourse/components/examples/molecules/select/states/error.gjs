import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";
import { createRetryingDisciplineApi } from "../../../../../lib/select-fixtures.js";

export default class ErrorSelectExample extends Component {
  @tracked value = null;

  api = createRetryingDisciplineApi();

  @action
  onChange(value) {
    this.value = value;
  }

  <template>
    <DSelect
      @identifier="sg-error"
      @labelField="name"
      @load={{this.api.search}}
      @onChange={{this.onChange}}
      @onClose={{this.api.reset}}
      @resolveValue={{this.api.find}}
      @texts={{hash
        placeholder=(i18n
          "styleguide.sections.select.placeholders.choose_discipline"
        )
      }}
      @value={{this.value}}
      @variant="button"
    />
  </template>
}
