import moment from "moment";
import {
  parseFilterToken,
  parseRelativeDate,
  TOPIC_DATE_FILTER,
} from "discourse/lib/filter-query-tokens";
import FilterSuggestions from "discourse/lib/filter-suggestions";
import Category from "discourse/models/category";
import { i18n } from "discourse-i18n";

export const RELATIVE_DATE_UNITS = {
  d: "days",
  w: "weeks",
  mo: "months",
  y: "years",
};

export const MAX_RELATIVE_DATE_AMOUNT = {
  d: 365_000,
  w: 52_000,
  mo: 12_000,
  y: 1_000,
};

const DATE_VALUE = /^\d{4}-\d{1,2}-\d{1,2}$/;

const FILTER_ICONS = {
  category: "folder",
  categories: "folder",
  tag: "tag",
  tags: "tag",
  "tag-group": "tags",
  tag_group: "tags",
  "created-by": "user-pen",
  user: "user",
  users: "user",
  group: "users",
  groups: "users",
  status: "list-check",
  order: "arrow-down-wide-short",
  in: "box-archive",
  topic: "hashtag",
  locale: "globe",
};

const IN_VALUE_ICONS = {
  bookmarked: "bookmark",
  muted: "bell-slash",
  normal: "bell",
  pinned: "thumbtack",
  regular: "bell",
  tracking: "bell",
  untagged: "tag",
  watching: "bell",
  "watching-first-post": "bell",
  watching_first_post: "bell",
};

const FILTER_ICON_PREFIXES = [
  ["likes", "heart"],
  ["views", "eye"],
  ["posters", "users"],
  ["posts", "comment"],
];

function underscore(name) {
  return name.replace(/-/g, "_");
}

/** Finds a category by slug, or by the `parent:child` path the server accepts. */
export function findCategory(slug) {
  return slug.includes(":")
    ? Category.findBySlugPath(slug.split(":"))
    : Category.findBySlug(slug);
}

export function calendarDate(value) {
  if (DATE_VALUE.test(value)) {
    const date = moment(value, "YYYY-MM-DD");
    if (date.isValid()) {
      return date;
    }
  }
}

export function isDateType(type) {
  return type === "date" || type === "absolute_date";
}

/**
 * Spells out number and date filters ("At least 5 likes", "Created in the
 * last 7 days"), since an icon and a bare value can't tell them apart.
 */
export function literalLabel({ filterName, value }, type) {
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

export function iconForFilter(filterName, tip, value) {
  if (tip?.icon) {
    return tip.icon;
  }

  if (filterName === "in" && value) {
    const parts = value.toLowerCase().split(",");
    const icons = new Set(parts.map((part) => IN_VALUE_ICONS[part]));
    if (!icons.has(undefined)) {
      if (icons.size === 1) {
        return [...icons][0];
      }
      if (
        [...icons].every((icon) => icon === "bell" || icon === "bell-slash")
      ) {
        return "bell";
      }
    }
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
export function coveredCategoryIds({ tips, tokens, index }) {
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
