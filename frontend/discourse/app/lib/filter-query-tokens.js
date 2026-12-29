// quotes only group when they open a value, so apostrophes inside words don't
const SEGMENT_PATTERN = /(?:(?<=^|[\s:,+])"[^"]*"|(?<=^|[\s:,+])'[^']*'|\S)+/g;
const PREFIX_PATTERN = /^(?:-=|=-|-|=)/;

const TAG_LIST =
  /-?tags?:[\p{L}\p{N}_.-]+(?:[ \t]*[,+][ \t]*[\p{L}\p{N}_.-]+)*(?:[ \t]*[,+][ \t]*$)?(?=\s|$)/u;
const SEGMENTS_WITH_TAG_LISTS = new RegExp(
  "(" + TAG_LIST.source + ")|" + SEGMENT_PATTERN.source,
  "gu"
);

/** Ignore spaces at tag separators while keeping quoted values and keywords intact. */
export function normalizeTagFilterSpacing(text) {
  if (!/[,+][ \t]|[ \t][,+]/.test(text)) {
    return text;
  }
  return text.replace(SEGMENTS_WITH_TAG_LISTS, (segment, tagList) =>
    tagList ? tagList.replace(/[ \t]+/g, "") : segment
  );
}

/**
 * @typedef {object} FilterQueryToken
 * @property {string} raw - the segment exactly as it appears in the query
 * @property {string} prefix - modifier such as `-` or `=` ("" when absent)
 * @property {string | null} filterName - e.g. "category"; null for free text
 * @property {string | null} value - text after the colon; null for free text
 */

/**
 * Splits a filter query into whitespace-separated segments, keeping quoted
 * values together.
 *
 * @param {string} text
 * @returns {string[]}
 */
export function splitFilterQuery(text) {
  return normalizeTagFilterSpacing(text || "").match(SEGMENT_PATTERN) || [];
}

/**
 * @param {string} raw
 * @returns {FilterQueryToken}
 */
export function parseFilterToken(raw) {
  const prefix = raw.match(PREFIX_PATTERN)?.[0] || "";
  const withoutPrefix = raw.substring(prefix.length);
  const colonIndex = withoutPrefix.indexOf(":");

  if (colonIndex <= 0) {
    return { raw, prefix: "", filterName: null, value: null };
  }

  return {
    raw,
    prefix,
    filterName: withoutPrefix.substring(0, colonIndex),
    value: withoutPrefix.substring(colonIndex + 1),
  };
}

const SIMPLE_NAME = /^[\p{L}\p{N}_.@-]+$/u;
const TAG_NAME = /^[\p{L}\p{N}_.-]+$/u;
const CATEGORY_PATH = /^[\p{L}\p{N}-]+(?::[\p{L}\p{N}-]+)*$/u;
export const TOPIC_DATE_FILTER =
  /^(created|activity|latest-post|bookmarked)-(before|after)$/;
const ABSOLUTE_DATE = /^[12]\d{3}-(?:0?[1-9]|1[0-2])-(?:0?[1-9]|[12]\d|3[01])$/;

export function findFilterTip(name, tips) {
  if (name) {
    const key = name + ":";
    return tips?.find(
      (tip) =>
        tip.name === key ||
        tip.alias === key ||
        tip.name === name ||
        tip.alias === name
    );
  }
}

/** Split at operators outside quoted values, retaining the spelling of each value. */
export function splitFilterValues(value, delimiters) {
  const values = [];
  const separators = [];
  let start = 0;
  let quote;
  for (let i = 0; i < value.length; i++) {
    const char = value[i];
    if (quote) {
      if (char === quote) {
        quote = null;
      }
    } else if (
      (char === '"' || char === "'") &&
      !value.slice(start, i).trim()
    ) {
      quote = char;
    } else if (delimiters.includes(char)) {
      values.push(value.slice(start, i));
      separators.push(char);
      start = i + 1;
    }
  }
  values.push(value.slice(start));
  return { values, separators };
}

export function isTopicId(value) {
  return /^\d+$/.test(value) && /[1-9]/.test(value);
}

function validListValue(value, tip) {
  if (tip.chip_merge.quoted) {
    return /^(?:"[^"]+"|'[^']+'|[^\s,"'+][^\s,+]*)$/u.test(value);
  }
  switch (tip.name) {
    case "category:":
      return CATEGORY_PATH.test(value);
    case "tag:":
      return TAG_NAME.test(value);
    case "topic:":
      return isTopicId(value);
    default:
      return SIMPLE_NAME.test(value);
  }
}

export function parseRelativeDate(value) {
  const match = /^(\d+)(d|w|mo|y)?$/.exec(value);
  if (match) {
    return { amount: match[1], unit: match[2] || "d" };
  }
}

function validBound(value, type) {
  if (type === "number") {
    return /^\d+$/.test(value);
  }
  return (
    ABSOLUTE_DATE.test(value) || (type === "date" && !!parseRelativeDate(value))
  );
}

function parseMergeableFilter(raw, tips, creatorKinds) {
  const { prefix, filterName, value } = parseFilterToken(raw);
  const tip = findFilterTip(filterName, tips);
  const rule = tip?.chip_merge;
  if (!rule || !value || (prefix.includes("=") && tip.type !== "category")) {
    return;
  }

  const key = prefix.replace("=-", "-=") + tip.name;
  if (rule.mode === "replace") {
    if (!prefix) {
      return { raw, key, mode: rule.mode, valid: validBound(value, tip.type) };
    }
    return;
  }

  const { values: parts, separators } = splitFilterValues(value, ",+");
  const values = parts.map((part) => part.trim());
  const delimiter = separators[0];
  if (
    separators.some((separator) => separator !== delimiter) ||
    (delimiter === "+" && rule.mode !== "all") ||
    !values.every((part) => validListValue(part, tip)) ||
    values.some((part) => rule.standalone?.includes(part)) ||
    (rule.only && !values.every((part) => rule.only.includes(part)))
  ) {
    return;
  }

  // Participant filters count resolved IDs against the number of requested names.
  if (
    delimiter === "+" &&
    ["username", "group"].includes(tip.type) &&
    new Set(values.map((part) => part.toLowerCase())).size !== values.length
  ) {
    return;
  }

  let kind = "";
  if (rule.mode === "same_type") {
    const kinds = new Set(
      values.map((part) =>
        creatorKinds?.get(part.replace(/^@/, "").toLowerCase())
      )
    );
    if (kinds.has(undefined) || kinds.size !== 1) {
      return;
    }
    [kind] = kinds;
  } else if (rule.mode !== "any" && rule.mode !== "all") {
    return;
  }

  const joiner = rule.mode === "all" && !prefix ? "+" : ",";
  return {
    raw,
    key: key + kind,
    mode: rule.mode,
    filterName,
    prefix,
    values,
    delimiter,
    joiner,
    wildcard: rule.wildcard,
  };
}

function formatFilter(group) {
  if (group.mode === "replace") {
    return group.raw;
  }
  const names = new Map();
  for (const value of group.values) {
    const key =
      group.mode === "all" || group.mode === "same_type"
        ? value.toLowerCase()
        : value;
    if (!names.has(key)) {
      names.set(key, value);
    }
  }
  const joined = names.has(group.wildcard)
    ? group.wildcard
    : [...names.values()].join(group.delimiter || group.joiner);
  return group.prefix + group.filterName + ":" + joined;
}

export function groupFilterTokens(tokens, tips, creatorKinds) {
  const result = [];
  const groups = new Map();
  for (const raw of tokens) {
    const filter = parseMergeableFilter(raw, tips, creatorKinds);
    if (!filter) {
      // An unparsed topic list can still contribute IDs to the server's sort order.
      const token = parseFilterToken(raw);
      if (token.filterName === "topic") {
        groups.delete(token.prefix + "topic:");
      }
      result.push(raw);
      continue;
    }
    if (filter.mode === "replace" && !filter.valid) {
      groups.delete(filter.key);
      result.push(raw);
      continue;
    }
    if (filter.delimiter && filter.delimiter !== filter.joiner) {
      result.push(formatFilter(filter));
      continue;
    }

    const existing = groups.get(filter.key);
    if (!existing) {
      groups.set(filter.key, filter);
      result.push(filter);
    } else if (filter.mode === "replace") {
      existing.raw = raw;
    } else {
      existing.values.push(...filter.values);
    }
  }
  return result.map((item) =>
    typeof item === "string" ? item : formatFilter(item)
  );
}

export function addFilterToken(tokens, raw, tips, creatorKinds) {
  const added = parseMergeableFilter(raw, tips, creatorKinds);
  // Adding to a single explicit "any" group extends the user's choice.
  if (added?.mode === "all" && !added.prefix && !added.delimiter) {
    const included = tokens
      .map((token) => parseMergeableFilter(token, tips, creatorKinds))
      .filter((filter) => filter?.key === added.key);
    if (included.length === 1 && included[0].delimiter === ",") {
      const group = included[0];
      return tokens.map((token) =>
        token === group.raw
          ? formatFilter({
              ...group,
              values: [...group.values, ...added.values],
            })
          : token
      );
    }
  }
  return groupFilterTokens([...tokens, raw], tips, creatorKinds);
}
