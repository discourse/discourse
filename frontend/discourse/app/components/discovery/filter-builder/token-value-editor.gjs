import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { concat } from "@ember/helper";
import { action } from "@ember/object";
import { guidFor } from "@ember/object/internals";
import { cancel } from "@ember/runloop";
import { service } from "@ember/service";
import FilterPickerList from "discourse/components/discovery/filter-builder/picker-list";
import withEventValue from "discourse/helpers/with-event-value";
import discourseDebounce from "discourse/lib/debounce";
import { isTopicId } from "discourse/lib/filter-query-tokens";
import FilterSuggestions from "discourse/lib/filter-suggestions";
import dCategoryBadge from "discourse/ui-kit/helpers/d-category-badge";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import dAutoFocus from "discourse/ui-kit/modifiers/d-auto-focus";
import { i18n } from "discourse-i18n";

export default class FilterTokenValueEditor extends Component {
  @service site;
  @service siteSettings;

  @tracked noTopicsFound = false;
  @tracked search = this.args.data.value || "";
  @tracked suggestions = [];

  inputId = `filter-value-${guidFor(this)}`;
  labelFor = (item) =>
    item.term ?? item.name.substring(this.queryPrefix.length);

  #requestId = 0;
  #searchTimer = null;
  #topicLookup;

  constructor() {
    super(...arguments);
    // The current value offers both continuations when the user reopens a list.
    const delimiters = this.args.data.delimiters || [];
    const isMultiValue =
      delimiters.some((d) => this.search.includes(d.name)) ||
      (this.args.data.listMode === "any" && this.search.includes(","));
    this.#fetchSuggestions(
      isMultiValue || this.args.data.listMode === "all" || this.isTopic
        ? this.search
        : ""
    );
  }

  willDestroy() {
    super.willDestroy(...arguments);
    cancel(this.#searchTimer);
  }

  get isTopic() {
    return this.args.data.filterName === "topic";
  }

  /**
   * The suggestions as listed, with an "exclude subcategories" row nested
   * under every category that has subcategories.
   */
  get items() {
    if (
      this.args.data.listMode === "all" &&
      this.search === this.args.data.value
    ) {
      const applied = (this.queryPrefix + this.search).toLowerCase();
      return this.suggestions.filter(
        (item) => item.name.toLowerCase() !== applied
      );
    }

    if (!this.args.data.isCategory) {
      return this.suggestions;
    }

    const covered = this.args.data.coveredCategoryIds;

    return this.suggestions
      .filter((item) => this.args.excluded || !covered.has(item.category?.id))
      .flatMap((item) =>
        item.category?.subcategories?.length
          ? [
              item,
              {
                excludeSubcategories: true,
                name: item.name,
                category: item.category,
                term: item.term,
                level: (item.level || 0) + 1,
              },
            ]
          : [item]
      );
  }

  get placeholder() {
    if (this.isTopic) {
      return i18n("filter.search_topic_placeholder");
    }
    return i18n("filter.edit_token_placeholder", {
      name: this.args.data.filterName,
    });
  }

  get queryPrefix() {
    return `${this.args.data.filterName}:`;
  }

  @action
  handleKeydown(event) {
    if (
      event.key === "Enter" &&
      !event.isComposing &&
      !event.defaultPrevented &&
      !event.currentTarget.hasAttribute("aria-activedescendant")
    ) {
      event.preventDefault();
      event.stopPropagation();
      this.submitDraft();
    }
  }

  @action
  selectSuggestion(suggestion) {
    if (this.args.data.isCategory && suggestion.category) {
      const value = suggestion.name.slice(this.queryPrefix.length);
      this.args.onCommit(value, !!suggestion.excludeSubcategories);
      return;
    }

    const value = suggestion.name.substring(this.queryPrefix.length);
    const delimiters = this.args.data.delimiters || [];

    // a trailing delimiter means the user wants to keep adding values
    if (delimiters.some((d) => value.endsWith(d.name))) {
      this.updateSearch(value);
      return;
    }

    this.args.onCommit(value);
  }

  @action
  async submitDraft() {
    const search = this.search;
    let value = search.trim();
    const delimiter = this.args.data.delimiters?.find(({ name }) =>
      value.endsWith(name)
    );
    if (delimiter) {
      value = value.slice(0, -delimiter.name.length).trimEnd();
    }
    if (!value || value === this.args.data.value) {
      this.args.onCommit(value);
    } else if (this.isTopic) {
      const ids = value.split(",").map((id) => id.trim());
      if (ids.every(isTopicId)) {
        this.args.onCommit(ids.join(","));
      } else {
        cancel(this.#searchTimer);
        if ((await this.#fetchSuggestions()) && this.items.length) {
          this.selectSuggestion(this.items[0]);
        }
      }
    } else if (
      this.args.data.isLocale ||
      this.args.data.hasPresets ||
      (this.args.data.isCategory && /\s/.test(value))
    ) {
      const choices = await this.#suggestionsFor(value);
      if (this.isDestroying || this.search !== search) {
        return;
      }
      const query = (this.queryPrefix + value).toLowerCase();
      const term = value.split(",").at(-1).trim().toLowerCase();
      const choice =
        choices.find(
          (item) =>
            item.name.toLowerCase() === query ||
            item.category?.name.toLowerCase() === term
        ) ?? choices[0];
      if (choice) {
        this.args.onCommit(choice.name.slice(this.queryPrefix.length));
      } else if (this.args.data.hasPresets) {
        // Plugins can register filter values without advertising a preset.
        this.args.onCommit(value);
      }
    } else {
      this.args.onCommit(value);
    }
  }

  @action
  updateSearch(value) {
    this.search = value;
    this.#requestId++;
    this.#topicLookup = null;
    this.suggestions = [];
    this.noTopicsFound = false;
    if (this.args.data.isLocale || this.args.data.hasPresets) {
      this.#fetchSuggestions(value);
      return;
    }
    cancel(this.#searchTimer);
    this.#searchTimer = discourseDebounce(this, this.#fetchSuggestions, 200);
  }

  async #fetchSuggestions(search = this.search) {
    const requestId = ++this.#requestId;

    try {
      const suggestions = await (this.isTopic
        ? (this.#topicLookup ??= this.#suggestionsFor(search))
        : this.#suggestionsFor(search));

      if (this.isDestroying || requestId !== this.#requestId) {
        return;
      }

      this.suggestions = suggestions;
      this.noTopicsFound =
        this.isTopic && /[^,\s]$/.test(search.trim()) && !suggestions.length;
      if (this.args.data.creatorKinds) {
        for (const item of this.suggestions) {
          if (item.kind) {
            this.args.data.creatorKinds.set(item.term.toLowerCase(), item.kind);
          }
        }
      }
      return true;
    } catch {
      if (requestId === this.#requestId) {
        this.#topicLookup = null;
      }
    }
  }

  #suggestionsFor(value) {
    return FilterSuggestions.getEditorSuggestions(
      this.args.data.filterName,
      value,
      this.args.data.tips,
      { site: this.site, siteSettings: this.siteSettings }
    );
  }

  <template>
    <div class="filter-navigation-token__editor">
      {{yield this.submitDraft}}
      <input
        aria-autocomplete="list"
        aria-controls={{if this.items.length (concat this.inputId "-options")}}
        aria-expanded={{if this.items.length "true" "false"}}
        aria-label={{this.placeholder}}
        autocapitalize="none"
        autocomplete="off"
        autocorrect="off"
        class="filter-navigation-token__editor-input"
        id={{this.inputId}}
        placeholder={{this.placeholder}}
        role="combobox"
        type="text"
        value={{this.search}}
        {{on "input" (withEventValue this.updateSearch)}}
        {{on "keydown" this.handleKeydown}}
        {{dAutoFocus selectText=true}}
      />

      {{#if this.items.length}}
        <FilterPickerList
          role="listbox"
          @entryFocus="none"
          @inputId={{this.inputId}}
          @items={{this.items}}
          @label={{this.placeholder}}
          @query={{this.search}}
          as |dropdown|
        >
          {{#each this.items as |item|}}
            <dropdown.item
              class={{dConcatClass
                "filter-navigation__tip-item"
                (if this.isTopic "--topic" (unless item.count "--stacked"))
                (if item.level (concat "--level-" item.level))
                (if item.excludeSubcategories "--exclude-subcategories")
              }}
              role="option"
              {{on "click" (fn this.selectSuggestion item)}}
            >
              {{#if item.excludeSubcategories}}
                <span class="filter-navigation__exclude-subcategories">
                  {{dIcon "ban"}}
                  <span>{{i18n
                      (if
                        @excluded
                        "filter.category_token.this_category_only"
                        "filter.category_token.exclude_subcategories"
                      )
                    }}</span>
                </span>
              {{else if item.category}}
                {{dCategoryBadge item.category allowUncategorized=true}}
              {{else}}
                <span class="filter-navigation__tip-name">
                  {{this.labelFor item}}
                </span>
                {{#if item.count}}
                  <span class="filter-navigation__tip-count">
                    {{item.count}}
                  </span>
                {{else if item.description}}
                  <span class="filter-navigation__tip-description">
                    {{item.description}}
                  </span>
                {{/if}}
              {{/if}}
            </dropdown.item>
          {{/each}}
        </FilterPickerList>
      {{else if this.noTopicsFound}}
        <span class="filter-navigation-token__empty" role="status">
          {{i18n "choose_topic.none_found"}}
        </span>
      {{/if}}
    </div>
  </template>
}
