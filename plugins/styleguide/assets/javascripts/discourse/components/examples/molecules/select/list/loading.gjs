import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import DSelectList from "discourse/ui-kit/select/d-select-list";
import { i18n } from "discourse-i18n";
import { delay, OBSERVATORIES } from "../../../../../lib/select-fixtures.js";

export default class ListLoadingExample extends Component {
  @tracked value = [];

  @action
  async load(filter, { signal }) {
    await delay(signal, 1500);
    return OBSERVATORIES.filter((site) =>
      site.name.toLowerCase().includes(filter.toLowerCase())
    );
  }

  @action
  onChange(value) {
    this.value = value;
  }

  <template>
    <DSelectList
      @identifier="sg-list-loading"
      @load={{this.load}}
      @onChange={{this.onChange}}
      @texts={{hash
        ariaLabel=(i18n "styleguide.sections.select.list_observatories_label")
        searchPlaceholder=(i18n
          "styleguide.sections.select.placeholders.search_observatories"
        )
      }}
      @value={{this.value}}
      @valueRecords={{OBSERVATORIES}}
    />
  </template>
}
