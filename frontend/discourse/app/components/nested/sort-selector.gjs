import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import DMenu from "discourse/float-kit/components/d-menu";
import DButton from "discourse/ui-kit/d-button";
import DDropdownMenu from "discourse/ui-kit/d-dropdown-menu";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

const SORT_OPTIONS = [
  { value: "top", labelKey: "nested_replies.sort.top" },
  { value: "hot", labelKey: "nested_replies.sort.hot" },
  { value: "new", labelKey: "nested_replies.sort.new" },
  { value: "old", labelKey: "nested_replies.sort.old" },
];

export default class NestedSortSelector extends Component {
  @service siteSettings;

  get sortOptions() {
    return SORT_OPTIONS.filter(
      (option) =>
        option.value !== "hot" ||
        this.siteSettings.nested_replies_hot_sort_enabled
    );
  }

  get currentSortLabel() {
    const current = this.sortOptions.find(
      (option) => option.value === this.args.current
    );
    return i18n(current?.labelKey || "nested_replies.sort.top");
  }

  get triggerTitle() {
    return i18n("nested_replies.sort.title", { sort: this.currentSortLabel });
  }

  get placement() {
    return this.args.placement || "bottom-start";
  }

  @action
  onRegisterApi(api) {
    this.menuApi = api;
  }

  @action
  changeSort(sort) {
    this.args.onChange(sort);
    this.menuApi.close();
  }

  <template>
    <div
      class={{if
        @compact
        "nested-sort-selector --compact"
        "nested-sort-selector"
      }}
    >
      {{#unless @compact}}
        <span class="nested-sort-selector__label">
          {{i18n "nested_replies.sort.label"}}:
        </span>
      {{/unless}}

      <DMenu
        @ariaLabel={{this.triggerTitle}}
        @identifier="nested-sort-selector"
        @modalForMobile={{true}}
        @onRegisterApi={{this.onRegisterApi}}
        @placement={{this.placement}}
        @title={{this.triggerTitle}}
        @triggerClass="btn-flat nested-sort-selector__trigger"
      >
        <:trigger>
          {{#if @compact}}
            {{dIcon "arrow-down-wide-short" class="nested-sort-selector__icon"}}
          {{/if}}
          <span class="d-button-label">{{this.currentSortLabel}}</span>
          {{dIcon "angle-down"}}
        </:trigger>

        <:content>
          <DDropdownMenu as |dropdown|>
            {{#each this.sortOptions as |option|}}
              <dropdown.item>
                <DButton
                  class={{if (eq @current option.value) "is-selected"}}
                  @action={{fn this.changeSort option.value}}
                  @translatedLabel={{i18n option.labelKey}}
                />
              </dropdown.item>
            {{/each}}
          </DDropdownMenu>
        </:content>
      </DMenu>
    </div>
  </template>
}
