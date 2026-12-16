import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import DSelectList from "discourse/ui-kit/select/d-select-list";
import { i18n } from "discourse-i18n";
import { SPACECRAFT } from "../../../../../lib/select-fixtures.js";

export default class ListHideSelectedExample extends Component {
  @tracked value = [301, 304];

  @action
  onChange(value) {
    this.value = value;
  }

  <template>
    <DSelectList
      @hideSelected={{true}}
      @identifier="sg-list-hide-selected"
      @labelField="name"
      @onChange={{this.onChange}}
      @options={{SPACECRAFT}}
      @texts={{hash
        ariaLabel=(i18n "styleguide.sections.select.list_spacecraft_label")
        searchPlaceholder=(i18n
          "styleguide.sections.select.placeholders.search_spacecraft"
        )
      }}
      @value={{this.value}}
    />
  </template>
}
