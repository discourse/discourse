import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";
import {
  fastObservationApi,
  pagedObservationApi,
} from "../../../../../lib/select-fixtures.js";

export default class ReloadSelectExample extends Component {
  @tracked value = null;

  api = this.args.speed === "fast" ? fastObservationApi : pagedObservationApi;

  @action
  onChange(value) {
    this.value = value;
  }

  <template>
    <DSelect
      @identifier={{@identifier}}
      @load={{this.api.search}}
      @onChange={{this.onChange}}
      @resolveValue={{this.api.find}}
      @texts={{hash
        placeholder=(i18n
          "styleguide.sections.select.placeholders.search_observations"
        )
      }}
      @value={{this.value}}
    />
  </template>
}
