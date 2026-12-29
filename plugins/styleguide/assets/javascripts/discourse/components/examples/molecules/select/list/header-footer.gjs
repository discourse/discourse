import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import DSelectList from "discourse/ui-kit/select/d-select-list";
import { i18n } from "discourse-i18n";
import { BIRDS, delay } from "../../../../../lib/select-fixtures.js";

export default class ListHeaderFooterExample extends Component {
  @tracked value = [];

  tags = BIRDS;

  @action
  async load(filter, { signal }) {
    await delay(signal, 400);
    return BIRDS.filter((bird) =>
      bird.label.toLowerCase().includes(filter.toLowerCase())
    );
  }

  @action
  onChange(value) {
    this.value = value;
  }

  <template>
    <DSelectList
      @hideSelected={{true}}
      @identifier="sg-list-header-footer"
      @labelField="label"
      @load={{this.load}}
      @maximum={{3}}
      @onChange={{this.onChange}}
      @texts={{hash
        ariaLabel=(i18n "styleguide.sections.select.list_birds_label")
        searchPlaceholder=(i18n "styleguide.sections.select.list_search")
      }}
      @value={{this.value}}
      @valueField="slug"
      @valueRecords={{this.tags}}
    >
      <:listHeader as |state|>
        {{#unless state.appliedFilter}}
          <span>{{i18n "styleguide.sections.select.list_suggested"}}</span>
        {{/unless}}
      </:listHeader>
      <:footer as |state|>
        {{i18n
          "styleguide.sections.select.list_remaining"
          count=state.remaining
        }}
      </:footer>
    </DSelectList>
  </template>
}
