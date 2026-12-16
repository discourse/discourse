import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import DSelectList from "discourse/ui-kit/select/d-select-list";
import { i18n } from "discourse-i18n";
import { pagedObservationApi } from "../../../../../lib/select-fixtures.js";

export default class ListPaginatedExample extends Component {
  @tracked value = [];

  @action
  onChange(value) {
    this.value = value;
  }

  <template>
    <DSelectList
      @identifier="sg-list-paginated"
      @load={{pagedObservationApi.search}}
      @onChange={{this.onChange}}
      @resolveValues={{pagedObservationApi.findMany}}
      @texts={{hash
        ariaLabel=(i18n "styleguide.sections.select.list_observations_label")
        searchPlaceholder=(i18n
          "styleguide.sections.select.placeholders.search_observations"
        )
      }}
      @value={{this.value}}
    />
  </template>
}
