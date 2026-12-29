import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";
import { pagedObservationApi } from "../../../../../lib/select-fixtures.js";

export default class PagedSelectExample extends Component {
  @tracked value = null;

  @action
  onChange(value) {
    this.value = value;
  }

  <template>
    <DSelect
      @identifier="sg-paged"
      @load={{pagedObservationApi.search}}
      @onChange={{this.onChange}}
      @resolveValue={{pagedObservationApi.find}}
      @texts={{hash
        placeholder=(i18n
          "styleguide.sections.select.placeholders.search_observations"
        )
      }}
      @value={{this.value}}
    />
  </template>
}
