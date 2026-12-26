import { ajax } from "discourse/lib/ajax";
import {
  findFilterTip,
  normalizeTagFilterSpacing,
  parseFilterToken,
  splitFilterQuery,
  splitFilterValues,
  TOPIC_DATE_FILTER,
} from "discourse/lib/filter-query-tokens";
import { searchForTerm } from "discourse/lib/search";
import { removeAccents } from "discourse/lib/utilities";
import Category from "discourse/models/category";
import { i18n } from "discourse-i18n";

const MAX_RESULTS = 20;
const EMPTY_SEGMENT = Object.freeze({
  word: "",
  prefix: "",
  filterName: null,
  value: null,
});
const customTypeSuggesters = new Map();

export function registerFilterTypeSuggester(type, callback) {
  customTypeSuggesters.set(type, callback);
}

export function resetFilterTypeSuggesters() {
  customTypeSuggesters.clear();
}

export function searchFilterOptions(options, query) {
  const search = query.trim().toLowerCase();
  if (!search) {
    return options;
  }

  const exact = [];
  const prefixes = [];
  const names = [];
  const descriptions = [];
  for (const option of options) {
    const labels = [option.term ?? option.name, option.alias]
      .filter(Boolean)
      .map((label) => label.toLowerCase());
    if (labels.includes(search) || labels.includes(search + ":")) {
      exact.push(option);
    } else if (labels.some((label) => label.startsWith(search))) {
      prefixes.push(option);
    } else if (labels.some((label) => label.includes(search))) {
      names.push(option);
    } else if (option.description?.toLowerCase().includes(search)) {
      descriptions.push(option);
    }
  }
  return [...exact, ...prefixes, ...names, ...descriptions];
}

function presetSuggestions(filterName, value, tips, only, prefix = "") {
  const key = filterName + ":";
  const { values } = splitFilterValues(value, ",");
  const search = values.pop();
  const previous = values.map((part) => part.trim());
  if (previous.length && !previous.every((term) => only?.includes(term))) {
    return [];
  }

  const options = [];
  for (const tip of tips) {
    if (!tip.name.startsWith(key) || tip.name === key) {
      continue;
    }
    const term = tip.name.slice(key.length);
    if (previous.length && (!only.includes(term) || previous.includes(term))) {
      continue;
    }
    options.push({
      ...tip,
      term,
      name: prefix + key + [...previous, term].join(","),
      isSuggestion: true,
    });
  }
  return searchFilterOptions(options, search);
}

/**
 * @typedef {{ name: string, description: string }} FilterOptionModifier
 * @typedef {{ id: number, name: string, slug: string }} FilterCategory
 * @typedef {{ available_locales: { value: string, name: string }[], available_content_localization_locales: { value: string }[] }} FilterLocaleSettings
 * @typedef {object} FilterTip
 * @property {string} name
 * @property {string} description
 * @property {string} [icon]
 * @property {string} [alias]
 * @property {number} [priority]
 * @property {string} [type]
 * @property {number} [min]
 * @property {import("discourse/models/topic-list").TopicListFilterOption["chip_merge"]} [chip_merge]
 * @property {FilterOptionModifier[]} [prefixes]
 * @property {FilterOptionModifier[]} [delimiters]
 * @property {FilterOptionModifier[]} [extra_entries]
 * @typedef {object} FilterSuggestion
 * @property {string} name
 * @property {string} [description]
 * @property {string} [term]
 * @property {boolean} [isSuggestion]
 * @property {FilterCategory} [category]
 * @property {FilterOptionModifier[]} [delimiters]
 */
export default class FilterSuggestions {
  /**
   * Main entry point - takes raw input text and available tips, returns suggestions
   * @param {string} text - The full input text from the user
   * @param {FilterTip[]} [tips] - Available filter tips from the server
   * @param {{ site?: { categories?: FilterCategory[] }, siteSettings?: FilterLocaleSettings }} [context]
   * @returns {Promise<{ suggestions: Array<FilterTip | FilterSuggestion>, activeFilter: string | null }>}
   */
  static async getSuggestions(text, tips = [], context = {}) {
    const lastSegment = parseLastSegment(normalizeTagFilterSpacing(text));

    if (!lastSegment.word) {
      return {
        suggestions: this.getTopLevelTips(tips),
        activeFilter: null,
      };
    }

    if (lastSegment.filterName) {
      const tip = this.findTipForFilter(lastSegment.filterName, tips);

      if (
        !tip?.type &&
        tip?.chip_merge?.only &&
        lastSegment.value.includes(",")
      ) {
        return {
          suggestions: presetSuggestions(
            lastSegment.filterName,
            lastSegment.value,
            tips,
            tip.chip_merge.only,
            lastSegment.prefix
          ),
          activeFilter: lastSegment.filterName,
        };
      }

      if (tip?.type) {
        const suggestions = await this.getFilterSuggestionsByType(
          tip,
          lastSegment,
          context
        );

        return {
          suggestions,
          activeFilter: lastSegment.filterName,
        };
      }
    }

    return {
      suggestions: this.filterTips(tips, lastSegment.word, lastSegment.prefix),
      activeFilter: null,
    };
  }

  static getTopLevelTips(tips) {
    return tips
      .filter((tip) => tip.priority === 1)
      .sort((a, b) => a.name.localeCompare(b.name))
      .slice(0, MAX_RESULTS);
  }

  static findTipForFilter(filterName, tips) {
    return findFilterTip(filterName, tips);
  }

  static async getEditorSuggestions(filterName, value, tips, context) {
    const tip = this.findTipForFilter(filterName, tips);
    if (filterName === "topic") {
      // Only leading IDs are list entries. The title itself can contain commas.
      const [, idList, term] = value.trim().match(/^((?:\d+\s*,\s*)*)(.*)$/s);
      if (!term) {
        return [];
      }

      const prefix = idList.replace(/\s/g, "");
      const previousIds = prefix.split(",");
      const { topics } = await searchForTerm(term, {
        typeFilter: "topic",
        restrictToArchetype: "regular",
        searchForId: true,
        skipSearchLog: true,
      });

      return topics
        .filter(({ id }) => !previousIds.includes(String(id)))
        .map(({ id, title }) => ({
          name: `topic:${prefix}${id}`,
          term: title,
          description: `#${id}`,
        }));
    }

    if (tip?.type) {
      return this.getFilterSuggestionsByType(
        tip,
        { filterName, value },
        context
      );
    }

    return presetSuggestions(filterName, value, tips, tip?.chip_merge?.only);
  }

  static filterTips(tips, searchTerm, prefix = "") {
    const filtered = [];
    searchTerm = searchTerm.toLowerCase();
    // remove prefix from search term
    if (prefix) {
      searchTerm = searchTerm.replace(prefix, "");
    }

    for (const tip of tips) {
      if (filtered.length >= MAX_RESULTS) {
        break;
      }

      const tipName = tip.name;
      let matches =
        tipName.includes(searchTerm) ||
        (tip.alias && tip.alias.includes(searchTerm));

      if (tipName === searchTerm) {
        matches = false;
      }
      if (!matches) {
        continue;
      }

      if (tip.prefixes) {
        if (prefix) {
          const matchingPrefix = tip.prefixes.find((p) => p.name === prefix);
          if (matchingPrefix) {
            filtered.push({
              ...tip,
              name: `${prefix}${tip.name}`,
              description: matchingPrefix.description || tip.description,
              isSuggestion: true,
            });
          }
        } else {
          filtered.push(tip);
          tip.prefixes.forEach((pfx) => {
            filtered.push({
              ...tip,
              name: `${pfx.name}${tip.name}`,
              description: pfx.description || tip.description,
              isSuggestion: true,
            });
          });
        }
      } else {
        filtered.push({
          ...tip,
          name: `${prefix}${tip.name}`,
          isSuggestion: true,
        });
      }
    }

    return filtered.sort((a, b) => {
      const aStarts = a.name.toLowerCase().startsWith(searchTerm);
      const bStarts = b.name.toLowerCase().startsWith(searchTerm);

      if (aStarts && !bStarts) {
        return -1;
      }
      if (!aStarts && bStarts) {
        return 1;
      }

      return a.name.length - b.name.length;
    });
  }

  static async getFilterSuggestionsByType(tip, segment, context) {
    const suggester = new FilterTypeValueSuggester(tip, segment, context);

    switch (tip.type) {
      case "category":
        return await suggester.getCategorySuggestions();
      case "tag":
        return await suggester.getTagSuggestions();
      case "tag_group":
        return await suggester.getTagGroupSuggestions();
      case "username":
        return await suggester.getUserSuggestions();
      case "group":
        return await suggester.getGroupSuggestions();
      case "locale":
        return suggester.getLocaleSuggestions();
      case "username_group_list":
        return await suggester.getUserSuggestions({ includeGroups: true });
      case "date":
        return suggester.getDateSuggestions();
      case "number":
        return suggester.getNumberSuggestions();
      default: {
        const customSuggester = customTypeSuggesters.get(tip.type);
        if (customSuggester) {
          return await suggester.getCustomSuggestions(customSuggester);
        }
        return [];
      }
    }
  }
}

function parseLastSegment(text) {
  if (!text || text.endsWith(" ")) {
    return EMPTY_SEGMENT;
  }

  const word = splitFilterQuery(text).at(-1);
  if (!word) {
    return EMPTY_SEGMENT;
  }
  const { prefix, filterName, value } = parseFilterToken(word);
  return {
    word,
    prefix: filterName ? prefix : word.match(/^(?:-=|=-|-|=)/)?.[0] || "",
    filterName,
    value,
  };
}

function categoryAncestors(category, byId) {
  const ancestors = [];
  let parent = byId.get(category.parent_category_id);

  while (parent && !ancestors.includes(parent)) {
    ancestors.unshift(parent);
    parent = byId.get(parent.parent_category_id);
  }

  return ancestors;
}

class FilterTypeValueSuggester {
  constructor(tip, segment, context) {
    this.tip = tip;
    this.segment = segment;
    this.context = context;
    this.prefix = segment.prefix || "";
    this.filterName = segment.filterName;

    this.parseMultiValue();
  }

  parseMultiValue() {
    const value = this.segment.value || "";

    const delimiters =
      this.tip.delimiters?.map((delimiter) => delimiter.name) ??
      (this.tip.chip_merge?.mode === "any" ? [","] : []);
    if (delimiters.length) {
      const { values: parts, separators } = splitFilterValues(
        value,
        delimiters
      );
      this.previousValues = parts
        .slice(0, -1)
        .map((p) => p.trim())
        .filter(Boolean);
      this.searchTerm = parts.at(-1).trim();
      this.valuePrefix = separators
        .map((separator, index) => parts[index].trim() + separator)
        .join("");
    } else {
      this.previousValues = [];
      this.searchTerm = value;
      this.valuePrefix = "";
    }
  }

  buildSuggestionName(term, valuePrefix = this.valuePrefix) {
    return `${this.prefix}${this.filterName}:${valuePrefix}${term}`;
  }

  prepareDelimiterSuggestions(results) {
    if (!this.tip.delimiters || this.tip.delimiters.length === 0) {
      return results;
    }
    results.forEach((r) => (r.delimiters = this.tip.delimiters));

    const normalize = (term) => this.#unquote(term || "").toLowerCase();
    const used = new Set(this.previousValues.map(normalize));
    results = results.filter((r) => !used.has(normalize(r.term)));

    const searchLower = normalize(this.searchTerm);
    if (searchLower && results.some((r) => normalize(r.term) === searchLower)) {
      this.tip.delimiters.forEach((delimiter) => {
        const valuePrefix =
          this.tip.chip_merge?.mode === "all" && this.previousValues.length
            ? this.previousValues.join(delimiter.name) + delimiter.name
            : this.valuePrefix;
        results.push({
          name: this.buildSuggestionName(
            `${this.searchTerm}${delimiter.name}`,
            valuePrefix
          ),
          description: delimiter.description,
          isSuggestion: true,
          delimiters: this.tip.delimiters,
        });
      });
    }

    return results;
  }

  async getCategorySuggestions() {
    const categories = this.context.site?.categories || [];
    const byId = new Map(categories.map((cat) => [cat.id, cat]));
    const normalize = (str) => removeAccents(str.toLowerCase());
    const searchNormalized = normalize(this.searchTerm);

    const matches = (cat) =>
      normalize(cat.name).includes(searchNormalized) ||
      normalize(cat.slug).includes(searchNormalized);

    // subcategories follow their parent so the hierarchy reads top-down, and
    // a matching parent brings its subcategories along
    return Category.sortCategories(categories)
      .filter(
        (cat) =>
          !searchNormalized ||
          matches(cat) ||
          categoryAncestors(cat, byId).some(matches)
      )
      .slice(0, MAX_RESULTS)
      .map((cat) => {
        const ancestors = categoryAncestors(cat, byId);
        // a full `parent:child` path stays unambiguous when child slugs repeat
        const term = [...ancestors, cat]
          .map((c) => decodeURIComponent(c.slug))
          .join(":");

        return {
          name: this.buildSuggestionName(term),
          description: cat.name,
          term,
          category: cat,
          level: ancestors.length,
          isSuggestion: true,
        };
      });
  }

  async getTagSuggestions() {
    try {
      const response = await ajax("/tags/filter/search.json", {
        data: { q: this.searchTerm || "", limit: 5 },
      });

      let results = response.results.map((tag) => ({
        name: this.buildSuggestionName(tag.name),
        description: `${tag.count}`,
        // a string so a zero count still renders
        count: `${tag.count}`,
        term: tag.name,
        isSuggestion: true,
      }));
      results = this.prepareDelimiterSuggestions(results);
      return results;
    } catch {
      return [];
    }
  }

  async getTagGroupSuggestions() {
    try {
      const response = await ajax("/tag_groups/filter/search.json", {
        data: { q: this.searchTerm || "", limit: 10 },
      });

      return response.results.map((tagGroup) => {
        const quotedName = this.quoteIfNeeded(tagGroup.name);

        return {
          name: this.buildSuggestionName(quotedName),
          description: tagGroup.tag_names?.join(", ") || "",
          term: quotedName,
          isSuggestion: true,
        };
      });
    } catch {
      return [];
    }
  }

  quoteIfNeeded(name) {
    if (
      !/[\s&\-()'"]/.test(name) &&
      !(this.tip.chip_merge?.quoted && /[,+]/.test(name))
    ) {
      return name;
    }

    return name.includes('"') ? `'${name}'` : `"${name}"`;
  }

  getLocaleSuggestions() {
    const settings = this.context.siteSettings;
    if (!settings?.available_content_localization_locales?.length) {
      return [];
    }
    const supported = new Map(
      settings.available_content_localization_locales.map(({ value }) => [
        value.toLowerCase(),
        value,
      ])
    );
    const previous = this.previousValues.map((code) =>
      supported.get(code.toLowerCase())
    );
    if (previous.includes(undefined)) {
      return [];
    }

    this.valuePrefix = previous.length ? previous.join(",") + "," : "";
    this.searchTerm =
      supported.get(this.searchTerm.toLowerCase()) ?? this.searchTerm;
    const normalize = (text) => removeAccents(text.toLowerCase());
    const term = normalize(this.searchTerm);
    const results = settings.available_locales
      .filter(
        ({ value, name }) =>
          supported.has(value.toLowerCase()) &&
          normalize(`${value} ${name || ""}`).includes(term)
      )
      .map(({ value, name }) => ({
        name: this.buildSuggestionName(value),
        term: value,
        description: name,
        isSuggestion: true,
      }));

    return this.prepareDelimiterSuggestions(results);
  }

  async getGroupSuggestions() {
    return this.prepareDelimiterSuggestions(await this.#fetchGroups());
  }

  async getUserSuggestions({ includeGroups = false } = {}) {
    const search = this.searchTerm.toLowerCase();
    const standalone = this.tip.chip_merge?.standalone || [];
    const previous = this.previousValues.map((value) => value.toLowerCase());
    if (previous.some((value) => standalone.includes(value))) {
      return [];
    }
    const shortcuts = (this.tip.extra_entries || [])
      .filter(
        ({ name, description }) =>
          !previous.includes(name) &&
          !(previous.length && standalone.includes(name)) &&
          (name.toLowerCase().includes(search) ||
            description.toLowerCase().includes(search))
      )
      .map(({ name, description }) => ({
        name: this.buildSuggestionName(name),
        description,
        term: name,
        isSuggestion: true,
      }));

    const [users, groups] = await Promise.all([
      this.#fetchUsers(),
      includeGroups ? this.#fetchGroups(5) : [],
    ]);
    const suggestions = this.prepareDelimiterSuggestions([
      ...shortcuts,
      ...users,
      ...groups,
    ]);

    const exact = (suggestion) => suggestion.term?.toLowerCase() === search;
    return suggestions
      .sort((a, b) => Number(exact(b)) - Number(exact(a)))
      .slice(0, MAX_RESULTS);
  }

  getDateSuggestions() {
    const useCalendarUnits =
      TOPIC_DATE_FILTER.test(this.filterName) && !/^\d+$/.test(this.searchTerm);
    const options = [
      { value: "1", key: "yesterday" },
      { value: useCalendarUnits ? "1w" : "7", key: "last_week" },
      { value: useCalendarUnits ? "1mo" : "30", key: "last_month" },
      { value: useCalendarUnits ? "1y" : "365", key: "last_year" },
    ];

    return options
      .map((opt) => ({
        name: this.buildSuggestionName(opt.value),
        description: i18n(`filter.description.${opt.key}`),
        term: opt.value,
        isSuggestion: true,
      }))
      .filter(
        (s) =>
          !this.searchTerm ||
          s.term.includes(this.searchTerm) ||
          s.description.toLowerCase().includes(this.searchTerm.toLowerCase())
      );
  }

  getNumberSuggestions() {
    const options = [
      { value: "0" },
      { value: "1" },
      { value: "5" },
      { value: "10" },
      { value: "20" },
    ];

    return options
      .filter((opt) => Number(opt.value) >= (this.tip.min ?? 0))
      .filter((opt) => !this.searchTerm || opt.value.includes(this.searchTerm))
      .map((opt) => ({
        name: this.buildSuggestionName(opt.value),
        term: opt.value,
        isSuggestion: true,
      }));
  }

  async getCustomSuggestions(callback) {
    try {
      const rawResults = await callback({
        searchTerm: this.#unquote(this.searchTerm),
        previousValues: this.previousValues,
        tip: this.tip,
        context: this.context,
      });

      const results = (rawResults || []).map((entry) => {
        const term = entry.quote ? this.quoteIfNeeded(entry.term) : entry.term;
        return {
          name: this.buildSuggestionName(term),
          description: entry.description,
          term,
          isSuggestion: true,
        };
      });

      return this.prepareDelimiterSuggestions(results);
    } catch {
      return [];
    }
  }

  #unquote(term) {
    return this.tip.chip_merge?.quoted
      ? term.replace(/^(["'])(.*)\1$/, "$2")
      : term;
  }

  async #fetchGroups(limit = 10) {
    const data = { limit };

    if (this.searchTerm) {
      data.term = this.searchTerm;
    }

    try {
      const response = await ajax("/groups/search.json", { data });

      return response.map((group) => ({
        name: this.buildSuggestionName(group.name),
        kind: "group",
        description: group.full_name || group.name,
        term: group.name,
        isSuggestion: true,
      }));
    } catch {
      return [];
    }
  }

  async #fetchUsers(limit = 10) {
    const data = { limit };

    if (this.searchTerm) {
      data.term = this.searchTerm;
    } else {
      data.last_seen_users = true;
    }

    try {
      const response = await ajax("/u/search/users.json", { data });

      return response.users.map((user) => ({
        name: this.buildSuggestionName(user.username),
        kind: "user",
        description: user.name || "",
        term: user.username,
        isSuggestion: true,
      }));
    } catch {
      return [];
    }
  }
}
