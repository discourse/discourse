import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { concat } from "@ember/helper";
import { action } from "@ember/object";
import { guidFor } from "@ember/object/internals";
import { service } from "@ember/service";
import { modifier } from "ember-modifier";
import { filterEditorData } from "discourse/components/discovery/filter-builder/helpers";
import FilterPickerList from "discourse/components/discovery/filter-builder/picker-list";
import FilterNavigationToken from "discourse/components/discovery/filter-builder/token";
import FilterTokenEditor from "discourse/components/discovery/filter-builder/token-editor";
import DMenu from "discourse/float-kit/components/d-menu";
import withEventValue from "discourse/helpers/with-event-value";
import {
  addFilterToken,
  groupFilterTokens,
  splitFilterQuery,
} from "discourse/lib/filter-query-tokens";
import { searchFilterOptions } from "discourse/lib/filter-suggestions";
import DButton from "discourse/ui-kit/d-button";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dAutoFocus from "discourse/ui-kit/modifiers/d-auto-focus";
import { i18n } from "discourse-i18n";

// most used first: where, what, who, then state, time and activity counts
const FILTER_ORDER = [
  "category",
  "tag",
  "group",
  "users",
  "created-by",
  "status",
  "in",
  "created-after",
  "activity-after",
  "order",
  "tag-group",
  "latest-post-after",
  "created-before",
  "activity-before",
  "latest-post-before",
  "likes-min",
  "posts-min",
  "views-min",
  "posters-min",
  "likes-op-min",
  "likes-max",
  "posts-max",
  "views-max",
  "posters-max",
  "likes-op-max",
  "bookmarked-after",
  "bookmarked-before",
  "locale",
  "topic",
];

class AddFilterMenu extends Component {
  /** The filter picked from the list, whose values now take its place. */
  @tracked chosen = null;

  @tracked search = "";

  inputId = `filter-picker-${guidFor(this)}`;
  labelFor = (tip) => tip.name.replace(/:$/, "");

  get editorData() {
    return filterEditorData({
      filterName: this.labelFor(this.chosen),
      tips: this.args.tips,
      tokens: this.args.tokens,
      creatorKinds: this.args.creatorKinds,
      onCommit: this.commit,
      onBack: this.backToFilters,
    });
  }

  get filters() {
    return searchFilterOptions(this.args.filters, this.search);
  }

  @action
  backToFilters() {
    this.chosen = null;
  }

  @action
  choose(tip) {
    if (tip.name.endsWith(":")) {
      this.chosen = tip;
    } else {
      this.args.onAdd(tip.name);
      this.args.close();
    }
  }

  @action
  commit(value, prefix) {
    if (value) {
      this.args.onAdd(`${prefix}${this.labelFor(this.chosen)}:${value}`);
    }
  }

  @action
  updateSearch(value) {
    this.search = value;
  }

  <template>
    {{#if this.chosen}}
      <FilterTokenEditor @close={{@close}} @data={{this.editorData}} />
    {{else}}
      <div class="filter-navigation-builder__menu">
        <div class="filter-navigation-builder__menu-header">
          <input
            aria-autocomplete="list"
            aria-controls={{concat this.inputId "-options"}}
            aria-expanded="true"
            aria-label={{i18n "filter.search_filters"}}
            autocapitalize="none"
            autocomplete="off"
            autocorrect="off"
            class="filter-navigation-builder__menu-search"
            id={{this.inputId}}
            placeholder={{i18n "filter.search_filters"}}
            role="combobox"
            type="text"
            value={{this.search}}
            {{on "input" (withEventValue this.updateSearch)}}
            {{dAutoFocus}}
          />
          {{#if @onEditAsText}}
            <DButton
              class="filter-navigation-builder__edit-as-text btn-default"
              @action={{@onEditAsText}}
              @ariaLabel="filter.edit_as_text"
              @icon="keyboard"
              @title="filter.edit_as_text"
            />
          {{/if}}
        </div>

        <FilterPickerList
          role="listbox"
          @entryFocus="first"
          @inputId={{this.inputId}}
          @items={{this.filters}}
          @label={{i18n "filter.search_filters"}}
          @query={{this.search}}
          as |dropdown|
        >
          {{#each this.filters as |tip|}}
            <dropdown.item
              class="filter-navigation__tip-item --stacked"
              data-filter={{tip.name}}
              role="option"
              {{on "click" (fn this.choose tip)}}
            >
              <span class="filter-navigation__tip-name">
                {{this.labelFor tip}}
              </span>
              {{#if tip.description}}
                <span class="filter-navigation__tip-description">
                  {{tip.description}}
                </span>
              {{/if}}
            </dropdown.item>
          {{/each}}
        </FilterPickerList>
      </div>
    {{/if}}
  </template>
}

/**
 * Shows the filter query as a row of tokens with an "Add filter" button,
 * for people who would rather not type the query syntax.
 */
export default class FilterNavigationBuilder extends Component {
  @service currentUser;
  @service site;

  @tracked tokens;

  creatorKinds = new Map();

  syncInitial = modifier((_element, [initialValue, tips]) => {
    if (initialValue === this.#lastInitial && tips === this.#lastTips) {
      return;
    }
    this.#lastInitial = initialValue;
    this.#lastTips = tips;

    const incoming = this.#initialTokens;
    if (incoming.join(" ") !== this.tokens.join(" ")) {
      this.tokens = incoming;
    }
  });

  #lastInitial;
  #lastTips;

  constructor() {
    super(...arguments);
    for (const group of this.site.groups || []) {
      this.creatorKinds.set(group.name.toLowerCase(), "group");
    }
    if (this.currentUser) {
      this.creatorKinds.set("me", "user");
      this.creatorKinds.set(this.currentUser.username.toLowerCase(), "user");
    }
    this.#lastInitial = this.args.initialInputValue;
    this.#lastTips = this.args.tips;
    this.tokens = this.#initialTokens;
  }

  // spelled out until there is something to compare the bare "+" against
  get addLabel() {
    return this.hasChips ? null : i18n("filter.add_filter");
  }

  get filters() {
    const rank = (tip) => {
      const index = FILTER_ORDER.indexOf(tip.name.replace(/:$/, ""));
      return index === -1 ? FILTER_ORDER.length : index;
    };

    // unlisted filters (e.g. from plugins) follow, priority ones first
    const tips = this.args.tips || [];
    const names = new Set(tips.map((tip) => tip.name));
    // Some audiences receive a complete option without its parent, such as in:untagged.
    return tips
      .filter((tip) => {
        const parent = tip.name.slice(0, tip.name.indexOf(":") + 1);
        return parent && (tip.name === parent || !names.has(parent));
      })
      .sort(
        (a, b) =>
          rank(a) - rank(b) ||
          (a.priority === 1 ? 0 : 1) - (b.priority === 1 ? 0 : 1) ||
          a.name.localeCompare(b.name)
      );
  }

  get hasChips() {
    return this.tokens.length > 0;
  }

  get #initialTokens() {
    return groupFilterTokens(
      splitFilterQuery(this.args.initialInputValue),
      this.args.tips,
      this.creatorKinds
    );
  }

  @action
  addToken(raw) {
    this.tokens = addFilterToken(
      this.tokens,
      raw,
      this.args.tips,
      this.creatorKinds
    );
    this.#submit();
  }

  @action
  editAsText() {
    this.args.onEditAsText?.();
  }

  @action
  editAsTextFromMenu(close) {
    close();
    this.args.onEditAsText();
  }

  @action
  removeToken(index) {
    this.tokens = this.tokens.filter((_, i) => i !== index);
    this.#submit();
  }

  @action
  replaceToken(index, ...replacements) {
    this.tokens = groupFilterTokens(
      this.tokens.flatMap((token, i) => (i === index ? replacements : token)),
      this.args.tips,
      this.creatorKinds
    );
    this.#submit();
  }

  #submit() {
    this.args.onChange(this.tokens.join(" "), true);
  }

  <template>
    <div
      class="filter-navigation-builder"
      {{this.syncInitial @initialInputValue @tips}}
    >
      {{#each this.tokens as |raw index|}}
        <FilterNavigationToken
          @creatorKinds={{this.creatorKinds}}
          @index={{index}}
          @onEdit={{this.editAsText}}
          @onRemove={{fn this.removeToken index}}
          @onReplace={{fn this.replaceToken index}}
          @raw={{raw}}
          @tips={{@tips}}
          @tokens={{this.tokens}}
        />
      {{/each}}

      <DMenu
        @ariaLabel={{i18n "filter.add_filter"}}
        @arrow={{false}}
        @icon="filter"
        @identifier="filter-navigation-builder-add"
        @label={{this.addLabel}}
        @placement="bottom-start"
        @title={{i18n "filter.add_filter"}}
        @triggerClass={{dConcatClass
          "filter-navigation-builder__add btn-default"
          (if this.hasChips "btn-icon no-text" "btn-icon-text")
        }}
      >
        <:content as |menu|>
          <AddFilterMenu
            @close={{menu.close}}
            @creatorKinds={{this.creatorKinds}}
            @filters={{this.filters}}
            @onAdd={{this.addToken}}
            @onEditAsText={{if
              @onEditAsText
              (fn this.editAsTextFromMenu menu.close)
            }}
            @tips={{@tips}}
            @tokens={{this.tokens}}
          />
        </:content>
      </DMenu>
    </div>
  </template>
}
