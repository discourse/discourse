import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";
import { cursorObservationApi } from "../../../../../lib/select-fixtures.js";

export default class CursorPagedSelectExample extends Component {
  @tracked value = null;

  @action
  onChange(value) {
    this.value = value;
  }

  <template>
    <DSelect
      @identifier="sg-paged-cursor"
      @load={{cursorObservationApi.search}}
      @onChange={{this.onChange}}
      @resolveValue={{cursorObservationApi.find}}
      @texts={{hash
        placeholder=(i18n
          "styleguide.sections.select.placeholders.search_observation_log"
        )
      }}
      @value={{this.value}}
    />
  </template>
}
