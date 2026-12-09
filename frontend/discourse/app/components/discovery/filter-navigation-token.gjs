import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { concat } from "@ember/helper";
import { action } from "@ember/object";
import { guidFor } from "@ember/object/internals";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import { cancel, next } from "@ember/runloop";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import moment from "moment";
import DSegmentedControl from "discourse/components/d-segmented-control";
import FilterPickerList from "discourse/components/discovery/filter-picker-list";
import DMenu from "discourse/float-kit/components/d-menu";
import withEventValue from "discourse/helpers/with-event-value";
import discourseDebounce from "discourse/lib/debounce";
import {
  isTopicId,
  parseFilterToken,
  parseRelativeDate,
  TOPIC_DATE_FILTER,
} from "discourse/lib/filter-query-tokens";
import FilterSuggestions from "discourse/lib/filter-suggestions";
import Category from "discourse/models/category";
import DButton from "discourse/ui-kit/d-button";
import DDatePicker from "discourse/ui-kit/d-date-picker";
import DNativeSelect from "discourse/ui-kit/d-native-select";
import dCategoryBadge from "discourse/ui-kit/helpers/d-category-badge";
import { categoryBadgeHTML } from "discourse/ui-kit/helpers/d-category-link";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

const FILTER_ICONS = {
  category: "folder",
  categories: "folder",
  tag: "tag",
  tags: "tag",
  "tag-group": "tags",
  tag_group: "tags",
  "created-by": "user",
  users: "user",
  group: "users",
  groups: "users",
  status: "circle-half-stroke",
  order: "arrow-down-wide-short",
  in: "inbox",
  topic: "hashtag",
  locale: "globe",
};

/** Finds a category by slug, or by the `parent:child` path the server accepts. */
export function findCategory(slug) {
  return slug.includes(":")
    ? Category.findBySlugPath(slug.split(":"))
    : Category.findBySlug(slug);
}

const RELATIVE_DATE_UNITS = { d: "days", w: "weeks", mo: "months", y: "years" };
const DATE_VALUE = /^\d{4}-\d{1,2}-\d{1,2}$/;

function calendarDate(value) {
  if (DATE_VALUE.test(value)) {
    const date = moment(value, "YYYY-MM-DD");
    if (date.isValid()) {
      return date;
    }
  }
}

/**
 * Spells out number and date filters ("At least 5 likes", "Created in the
 * last 7 days"), since an icon and a bare value can't tell them apart.
 */
function literalLabel({ filterName, value }, type) {
  if (/-(min|max)$/.test(filterName) && /^\d+$/.test(value)) {
    const label = i18n(`filter.token_label.${underscore(filterName)}`, {
      count: Number(value),
      translatedFallback: value,
    });
    return label === value ? null : label;
  }

  const supportsRelative = TOPIC_DATE_FILTER.test(filterName);
  if (!supportsRelative && type !== "absolute_date") {
    return null;
  }

  const key = `filter.token_label.${underscore(filterName)}`;
  const date = calendarDate(value)?.format("ll");
  if (date) {
    return i18n(`${key}_date`, { date, defaultValue: date });
  }

  const relative = supportsRelative && parseRelativeDate(value);
  if (!relative) {
    return null;
  }

  const count = Number(relative.amount);
  return count === 0
    ? i18n(`${key}_today`)
    : i18n(`${key}_${RELATIVE_DATE_UNITS[relative.unit]}`, { count });
}

function underscore(name) {
  return name.replace(/-/g, "_");
}

const FILTER_ICON_PREFIXES = [
  ["likes", "heart"],
  ["views", "eye"],
  ["posters", "users"],
  ["posts", "comment"],
];

function isDateType(type) {
  return type === "date" || type === "absolute_date";
}

function iconForFilter(filterName, tip) {
  if (tip?.icon) {
    return tip.icon;
  }

  if (FILTER_ICONS[filterName]) {
    return FILTER_ICONS[filterName];
  }

  const match = FILTER_ICON_PREFIXES.find(([prefix]) =>
    filterName.startsWith(prefix)
  );
  if (match) {
    return match[1];
  }

  return isDateType(tip?.type) ? "calendar-days" : "filter";
}

/**
 * Categories another include filter already covers along with their
 * subcategories; offering them again would only repeat that filter.
 * An "only" filter covers nothing, so its subcategories can still be added.
 */
function coveredCategoryIds({ tips, tokens, index }) {
  const ids = new Set();

  (tokens || []).forEach((raw, i) => {
    if (i === index) {
      return;
    }

    const other = parseFilterToken(raw);
    const tip = FilterSuggestions.findTipForFilter(other.filterName, tips);

    if (tip?.type !== "category" || !other.value || /[-=]/.test(other.prefix)) {
      return;
    }

    other.value
      .split(",")
      .map(findCategory)
      .filter(Boolean)
      .forEach((category) =>
        category.descendants.forEach((c) => ids.add(c.id))
      );
  });

  return ids;
}

/**
 * What a value picker needs to edit `{prefix}{filterName}:{value}`.
 *
 * @param {object} options
 * @param {string} options.filterName
 * @param {string} [options.prefix]
 * @param {string} [options.value]
 * @param {object[]} [options.tips]
 * @param {string[]} [options.tokens] - every token in the query
 * @param {number} [options.index] - this token's place in `tokens`, if any
 * @param {(value: string, prefix: string) => void} options.onCommit
 * @param {Map<string, string>} [options.creatorKinds]
 * @param {() => void} [options.onBack] - shows a back button in the heading
 */
export function filterEditorData({
  filterName,
  prefix = "",
  value = "",
  tips = [],
  tokens,
  index,
  onCommit,
  onBack,
  creatorKinds,
}) {
  const tip = FilterSuggestions.findTipForFilter(filterName, tips);
  const isCategory = tip?.type === "category";

  return {
    prefix,
    filterName,
    value,
    canExclude:
      filterName !== "order" &&
      (!!tip ||
        tips.some((option) => option.name === `${filterName}:${value}`)),
    delimiters: tip?.delimiters,
    isCategory,
    isLocale: tip?.type === "locale",
    hasPresets:
      !tip?.type &&
      tips.some(
        (option) =>
          option.name.startsWith(filterName + ":") &&
          option.name !== filterName + ":"
      ),
    dateType: isDateType(tip?.type) ? tip.type : null,
    listMode: tip?.chip_merge?.mode,
    creatorKinds: tip?.chip_merge?.mode === "same_type" ? creatorKinds : null,
    coveredCategoryIds: isCategory
      ? coveredCategoryIds({ tips, tokens, index })
      : new Set(),
    tips,
    onCommit,
    onBack,
  };
}

class FilterTokenDateEditor extends Component {
  @service site;

  @tracked amount;
  @tracked calendarReady = false;
  @tracked unit;

  calendarId = `filter-token-calendar-${guidFor(this)}`;
  maxDate = this.args.data.dateType === "absolute_date" ? null : new Date();

  constructor() {
    super(...arguments);
    const relative = parseRelativeDate(this.args.data.value);
    this.amount = relative?.amount || "";
    this.unit = relative?.unit || "d";
  }

  get unitOptions() {
    const units = TOPIC_DATE_FILTER.test(this.args.data.filterName)
      ? RELATIVE_DATE_UNITS
      : { d: "days" };
    return Object.entries(units).map(([value, unit]) => ({
      value,
      label: i18n(`filter.date_editor.${unit}`, { count: Number(this.amount) }),
    }));
  }

  get relativeValue() {
    if (
      /^\d+$/.test(this.amount) &&
      Number.isSafeInteger(Number(this.amount))
    ) {
      return Number(this.amount) + (this.unit === "d" ? "" : this.unit);
    }
  }

  get selectedDate() {
    return calendarDate(this.args.data.value)?.format("YYYY-MM-DD") ?? null;
  }

  @action
  commit(value) {
    this.args.onCommit(String(value));
  }

  @action
  calendarContainerInserted() {
    next(() => (this.calendarReady = true));
  }

  @action
  focusAmount(element) {
    element.focus();
    element.select();
  }

  @action
  updateAmount(value) {
    this.amount = value;
  }

  @action
  updateUnit(value) {
    this.unit = value;
  }

  @action
  applyRelative() {
    if (this.relativeValue) {
      this.commit(this.relativeValue);
    }
  }

  @action
  submitDraft() {
    if (this.amount) {
      this.applyRelative();
    } else if (this.selectedDate) {
      this.commit(this.selectedDate);
    }
  }

  @action
  handleAmountKeydown(event) {
    if (event.key !== "Enter") {
      return;
    }
    event.preventDefault();
    event.stopPropagation();

    this.applyRelative();
  }

  <template>
    <div class="filter-navigation-token__editor --date">
      {{yield this.submitDraft}}

      {{#if (eq @data.dateType "date")}}
        <section class="filter-navigation-token__date-section">
          <h3 class="filter-navigation-token__date-heading">
            {{i18n "filter.date_editor.relative"}}
          </h3>
          <div class="filter-navigation-token__relative-controls">
            <input
              aria-label={{i18n "filter.date_editor.amount"}}
              class="filter-navigation-token__relative-amount"
              inputmode="numeric"
              min="0"
              placeholder="14"
              type="number"
              value={{this.amount}}
              {{on "input" (withEventValue this.updateAmount)}}
              {{on "keydown" this.handleAmountKeydown}}
              {{didInsert this.focusAmount}}
            />
            <DNativeSelect
              aria-label={{i18n "filter.date_editor.unit"}}
              disabled={{eq this.unitOptions.length 1}}
              @includeNone={{false}}
              @onChange={{this.updateUnit}}
              @value={{this.unit}}
              as |select|
            >
              {{#each this.unitOptions as |unit|}}
                <select.Option
                  @value={{unit.value}}
                >{{unit.label}}</select.Option>
              {{/each}}
            </DNativeSelect>
            <DButton
              class="btn-default"
              @action={{this.applyRelative}}
              @disabled={{not this.relativeValue}}
              @icon="check"
              @title="filter.date_editor.apply"
            />
          </div>
        </section>
      {{/if}}

      <section class="filter-navigation-token__date-section">
        <h3 class="filter-navigation-token__date-heading">
          {{i18n "filter.date_editor.specific_date"}}
        </h3>
        <div
          class="filter-navigation-token__calendar date-picker-container"
          id={{this.calendarId}}
          {{didInsert this.calendarContainerInserted}}
        ></div>
        {{! the picker looks its container up by id, so it must be in the document first }}
        {{#if this.calendarReady}}
          {{! on desktop the inline calendar is the control; the field stays for screen readers }}
          <DDatePicker
            class={{dConcatClass
              "filter-navigation-token__date-input"
              (unless this.site.mobileView "sr-only")
            }}
            @containerId={{this.calendarId}}
            @maxDate={{this.maxDate}}
            @onSelect={{this.commit}}
            @value={{readonly this.selectedDate}}
          />
        {{/if}}
      </section>
    </div>
  </template>
}

class FilterTokenValueEditor extends Component {
  @service site;
  @service siteSettings;

  @tracked search = this.args.data.value || "";
  @tracked suggestions = [];
  @tracked noTopicsFound = false;

  requestId = 0;

  searchTimer = null;
  inputId = `filter-value-${guidFor(this)}`;
  labelFor = (item) =>
    item.term ?? item.name.substring(this.queryPrefix.length);

  #topicLookup;

  constructor() {
    super(...arguments);
    // The current value offers both continuations when the user reopens a list.
    const delimiters = this.args.data.delimiters || [];
    const isMultiValue =
      delimiters.some((d) => this.search.includes(d.name)) ||
      (this.args.data.listMode === "any" && this.search.includes(","));
    this.fetchSuggestions(
      isMultiValue || this.args.data.listMode === "all" || this.isTopic
        ? this.search
        : ""
    );
  }

  willDestroy() {
    super.willDestroy(...arguments);
    cancel(this.searchTimer);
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

  async fetchSuggestions(search = this.search) {
    const requestId = ++this.requestId;

    try {
      const suggestions = await (this.isTopic
        ? (this.#topicLookup ??= this.#suggestionsFor(search))
        : this.#suggestionsFor(search));

      if (this.isDestroying || requestId !== this.requestId) {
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
      if (requestId === this.requestId) {
        this.#topicLookup = null;
      }
    }
  }

  @action
  updateSearch(value) {
    this.search = value;
    this.requestId++;
    this.#topicLookup = null;
    this.suggestions = [];
    this.noTopicsFound = false;
    if (this.args.data.isLocale || this.args.data.hasPresets) {
      this.fetchSuggestions(value);
      return;
    }
    cancel(this.searchTimer);
    this.searchTimer = discourseDebounce(this, this.fetchSuggestions, 200);
  }

  @action
  focusInput(element) {
    element.focus();
    element.select();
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
        cancel(this.searchTimer);
        if ((await this.fetchSuggestions()) && this.items.length) {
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
        {{didInsert this.focusInput}}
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

/** Picks a value for one filter: a calendar for dates, otherwise a list. */
export class FilterTokenEditor extends Component {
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

/**
 * A committed segment of the filter query rendered as a removable chip.
 * Filters (`name:value`) get a value picker; free text is edited inline.
 */
export default class FilterNavigationToken extends Component {
  get token() {
    return parseFilterToken(this.args.raw);
  }

  get isFilter() {
    return !!this.token.filterName;
  }

  get tip() {
    return FilterSuggestions.findTipForFilter(
      this.token.filterName,
      this.args.tips || []
    );
  }

  get isCategory() {
    return this.tip?.type === "category";
  }

  /** Every category in the value, or none if any slug is unknown. */
  get categories() {
    if (!this.isCategory || !this.token.value) {
      return [];
    }

    const categories = this.token.value.split(",").map(findCategory);
    return categories.every(Boolean) ? categories : [];
  }

  get includesSubcategories() {
    return !this.token.prefix.includes("=");
  }

  /** Descendants of the chosen categories, mirroring the server's lookup. */
  get subcategories() {
    const chosen = new Set(this.categories.map((c) => c.id));
    const found = new Map();

    for (const category of this.categories) {
      for (const descendant of category.descendants) {
        if (!chosen.has(descendant.id)) {
          found.set(descendant.id, descendant);
        }
      }
    }

    return [...found.values()];
  }

  /** "{badges} only", when subcategories exist but are left out. */
  get onlyLabel() {
    if (this.includesSubcategories || !this.subcategories.length) {
      return null;
    }

    const badges = this.categories
      // a link here would navigate away instead of opening the picker
      .map((c) =>
        categoryBadgeHTML(c, { allowUncategorized: true, link: false })
      )
      .join(", ");

    return trustHTML(
      i18n("filter.category_token.only", { categories: badges })
    );
  }

  get isExcluded() {
    return this.token.prefix.includes("-") && this.token.filterName !== "order";
  }

  get excludedValue() {
    const categories = this.categories;
    if (!categories.length) {
      return this.token.value;
    }

    const names = categories.map((category) => category.name).join(", ");
    return this.includesSubcategories || !this.subcategories.length
      ? names
      : i18n("filter.category_token.only", { categories: names });
  }

  get excludedLabel() {
    const condition = literalLabel(this.token, this.tip?.type);
    return condition
      ? i18n("filter.excluded_condition", { condition })
      : i18n("filter.excluded_value", {
          name: this.token.filterName,
          value: this.excludedValue,
        });
  }

  get displayPrefix() {
    if (this.isExcluded) {
      return "";
    }
    return this.isCategory
      ? this.token.prefix.replace("=", "")
      : this.token.prefix;
  }

  get icon() {
    if (!this.isFilter) {
      return null;
    }
    // the category badge already says what it is
    if (this.categories.length) {
      return null;
    }
    return iconForFilter(this.token.filterName, this.tip);
  }

  get displayValue() {
    return literalLabel(this.token, this.tip?.type) ?? this.token.value;
  }

  get editorData() {
    return filterEditorData({
      filterName: this.token.filterName,
      prefix: this.token.prefix,
      value: this.token.value,
      tips: this.args.tips,
      tokens: this.args.tokens,
      index: this.args.index,
      creatorKinds: this.args.creatorKinds,
      onCommit: this.commitValue,
    });
  }

  get removeLabel() {
    return i18n("filter.remove_token", { token: this.args.raw });
  }

  get editLabel() {
    if (this.isExcluded) {
      return i18n("filter.edit_excluded_token", {
        name: this.token.filterName,
        value: this.excludedValue,
      });
    }
    return i18n("filter.edit_token", { name: this.token.filterName });
  }

  @action
  commitValue(value, prefix = this.token.prefix) {
    if (!value) {
      this.args.onRemove();
      return;
    }

    const { filterName, prefix: previousPrefix } = this.token;
    if (
      this.isCategory &&
      prefix.includes("=") !== previousPrefix.includes("=") &&
      value.includes(",")
    ) {
      // The subcategory choice belongs to the selected row at the end of the list.
      const categories = value.split(",");
      const selected = categories.pop();
      this.args.onReplace(
        `${previousPrefix}${filterName}:${categories.join(",")}`,
        `${prefix}${filterName}:${selected}`
      );
    } else {
      this.args.onReplace(`${prefix}${filterName}:${value}`);
    }
  }

  <template>
    <span
      class={{dConcatClass
        "filter-navigation-token"
        (if this.isFilter "--filter" "--text")
        (if this.token.prefix "--prefixed")
      }}
      data-filter={{this.token.filterName}}
      data-token={{@raw}}
      title={{@raw}}
    >
      {{#if this.isFilter}}
        {{#if (or this.icon this.displayPrefix)}}
          <span class="filter-navigation-token__name">
            {{#if this.displayPrefix}}
              <span class="filter-navigation-token__prefix">
                {{this.displayPrefix}}
              </span>
            {{/if}}
            {{#if this.icon}}
              {{dIcon this.icon}}
            {{/if}}
          </span>
        {{/if}}

        <DMenu
          @ariaLabel={{this.editLabel}}
          @arrow={{false}}
          @identifier="filter-navigation-token-editor"
          @placement="bottom-start"
          @triggerClass="filter-navigation-token__value btn-transparent"
        >
          <:trigger>
            {{#if this.isExcluded}}
              {{this.excludedLabel}}
            {{else if this.onlyLabel}}
              <span class="filter-navigation-token__category-only">
                {{this.onlyLabel}}
              </span>
            {{else if this.categories.length}}
              <span class="filter-navigation-token__categories">
                {{#each this.categories as |category|}}
                  {{dCategoryBadge category allowUncategorized=true}}
                {{/each}}
              </span>
            {{else if this.token.value}}
              {{this.displayValue}}
            {{else}}
              <span class="filter-navigation-token__value-placeholder">…</span>
            {{/if}}
          </:trigger>
          <:content as |menu|>
            <FilterTokenEditor
              @close={{menu.close}}
              @data={{this.editorData}}
            />
          </:content>
        </DMenu>
      {{else}}
        <button
          class="filter-navigation-token__text"
          type="button"
          {{on "click" @onEdit}}
        >
          {{@raw}}
        </button>
      {{/if}}

      <DButton
        class="filter-navigation-token__remove btn-transparent"
        @action={{@onRemove}}
        @icon="xmark"
        @translatedAriaLabel={{this.removeLabel}}
        @translatedTitle={{this.removeLabel}}
      />
    </span>
  </template>
}
