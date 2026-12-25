import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { guidFor } from "@ember/object/internals";
import DSegmentedControl from "discourse/components/d-segmented-control";
import FilterTokenDateEditor from "discourse/components/discovery/filter-builder/token-date-editor";
import FilterTokenValueEditor from "discourse/components/discovery/filter-builder/token-value-editor";
import DButton from "discourse/ui-kit/d-button";
import { i18n } from "discourse-i18n";

/** Picks a value for one filter: a calendar for dates, otherwise a list. */
export default class FilterTokenEditor extends Component {
  @tracked mode = this.args.data.prefix.includes("-") ? "exclude" : "include";

  modeName = guidFor(this);
  modes = [
    { value: "include", label: i18n("filter.match_mode.include") },
    { value: "exclude", label: i18n("filter.match_mode.exclude") },
  ];

  @action
  commit(value, only = this.args.data.prefix.includes("=")) {
    const prefix = (this.mode === "exclude" ? "-" : "") + (only ? "=" : "");
    this.args.data.onCommit(value, prefix);
    this.args.close();
  }

  @action
  selectMode(submitDraft, mode) {
    this.mode = mode;
    if (this.args.data.value) {
      submitDraft();
    }
  }

  <template>
    {{#let
      (if @data.dateType FilterTokenDateEditor FilterTokenValueEditor)
      as |Editor|
    }}
      <Editor
        @data={{@data}}
        @excluded={{eq this.mode "exclude"}}
        @onCommit={{this.commit}}
        as |submitDraft|
      >
        <div class="filter-navigation-token__editor-heading">
          {{#if @data.onBack}}
            <DButton
              class="filter-navigation-token__editor-back btn-transparent"
              @action={{@data.onBack}}
              @icon="chevron-left"
              @title="filter.back_to_filters"
            />
          {{/if}}
          <span class="filter-navigation-token__editor-title">
            {{@data.filterName}}
          </span>
          {{#if @data.canExclude}}
            <DSegmentedControl
              class="filter-navigation-token__match-mode"
              @items={{this.modes}}
              @label="filter.match_mode.label"
              @name={{this.modeName}}
              @onSelect={{fn this.selectMode submitDraft}}
              @size="small"
              @value={{this.mode}}
            />
          {{/if}}
        </div>
      </Editor>
    {{/let}}
  </template>
}
