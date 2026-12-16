import { camelCaseToDash } from "discourse/lib/case-converter";
import {
  bbCodeAttributeTokens,
  parseBBCodeTag,
  QUOTATION_MARKS,
  serializeBBCodeAttr,
} from "./features/bbcode-block.js";

const NAME_PATTERN = /^[a-zA-Z_][a-zA-Z0-9_-]*$/;

// Match the names actually exposed by applyDataAttributes in the renderer.
function renderedAttributeName(name) {
  return camelCaseToDash(name.replace(/[^a-z0-9-]/gi, ""));
}

const BBCODE_WHITESPACE_PATTERN = /\s/;

const QUOTATION_CLOSE_BY_OPEN = new Map(
  QUOTATION_MARKS.map(([open, close]) => [open, close])
);
const QUOTATION_CHARACTERS = new Set(
  QUOTATION_MARKS.flatMap((pair) => [...pair])
);
const QUOTATION_CLOSERS = new Set(QUOTATION_CLOSE_BY_OPEN.values());

function isBBCodeNameChar(char) {
  if (!char) {
    return false;
  }

  const code = char.charCodeAt(0);

  return (
    code === 45 || // -
    code === 95 || // _
    (code >= 48 && code <= 57) || // 0-9
    (code >= 65 && code <= 90) || // A-Z
    (code >= 97 && code <= 122) // a-z
  );
}

function isBBCodeWhitespace(char) {
  return BBCODE_WHITESPACE_PATTERN.test(char);
}

/**
 * Lex one possible opening without reparsing overlapping suffixes.
 *
 * Failed candidates return the first position that can affect subsequent
 * parsing. Brackets already consumed as part of an attribute value are not
 * reconsidered, which keeps the scan strictly forward-moving.
 */
function scanOpeningTag(
  raw,
  start,
  lineEnd,
  lastQuotationClose,
  lastClosingBracket
) {
  let cursor = start + 1;

  if (!isBBCodeNameChar(raw[cursor])) {
    return { resume: cursor };
  }

  const nameStart = cursor;
  while (cursor < lineEnd && isBBCodeNameChar(raw[cursor])) {
    cursor++;
  }

  const tag = raw.slice(nameStart, cursor).toLowerCase();

  // Preserve the legacy unquoted [quote=...] / [details=...] grammar.
  if ((tag === "quote" || tag === "details") && raw[cursor] === "=") {
    const valueStart = cursor + 1;

    if (
      valueStart < lineEnd &&
      !QUOTATION_CHARACTERS.has(raw[valueStart]) &&
      lastClosingBracket >= valueStart + 2
    ) {
      cursor = valueStart + 2;

      while (raw[cursor] !== "]") {
        cursor++;
      }

      return { end: cursor + 1, tag };
    }
  }

  while (true) {
    if (raw[cursor] === "=") {
      cursor++;

      const valueStart = cursor;
      if (valueStart >= lineEnd) {
        return { resume: lineEnd };
      }

      const quotationClose = QUOTATION_CLOSE_BY_OPEN.get(raw[cursor]);
      const lastClose = quotationClose
        ? (lastQuotationClose.get(quotationClose) ?? -1)
        : -1;

      // The regexp requires at least one character inside a quoted value.
      // If no matching close exists on this line, the Markdown grammar falls
      // back to treating the quotation mark as part of an unquoted value.
      if (
        quotationClose &&
        cursor + 1 < lineEnd &&
        raw[cursor + 1] !== quotationClose &&
        lastClose > cursor + 1
      ) {
        cursor++;

        while (raw[cursor] !== quotationClose) {
          cursor++;
        }

        cursor++;
      } else {
        while (
          cursor < lineEnd &&
          raw[cursor] !== "]" &&
          !isBBCodeWhitespace(raw[cursor])
        ) {
          cursor++;
        }

        if (cursor === valueStart) {
          return { resume: cursor };
        }
      }
    }

    if (cursor >= lineEnd) {
      return { resume: lineEnd };
    }

    if (raw[cursor] === "]") {
      return { end: cursor + 1, tag };
    }

    if (isBBCodeWhitespace(raw[cursor])) {
      while (cursor < lineEnd && isBBCodeWhitespace(raw[cursor])) {
        cursor++;
      }

      if (cursor >= lineEnd) {
        return { resume: lineEnd };
      }

      if (raw[cursor] === "]") {
        return { end: cursor + 1, tag };
      }
    }

    if (!isBBCodeNameChar(raw[cursor])) {
      return { resume: cursor };
    }

    while (cursor < lineEnd && isBBCodeNameChar(raw[cursor])) {
      cursor++;
    }
  }
}

/** Find opening tags using the same grammar as the Markdown engine. */
export function scanBBCodeTags(raw, tag) {
  const candidates = [];
  let lineStart = 0;

  while (lineStart < raw.length) {
    let lineEnd = lineStart;
    let lastClosingBracket = -1;
    const lastQuotationClose = new Map();

    // First pass over the line records delimiters needed to resolve quoted
    // values without repeatedly searching the remaining suffix.
    while (lineEnd < raw.length) {
      const char = raw[lineEnd];

      if (char === "\r" || char === "\n") {
        break;
      }

      if (char === "]") {
        lastClosingBracket = lineEnd;
      }

      if (QUOTATION_CLOSERS.has(char)) {
        lastQuotationClose.set(char, lineEnd);
      }

      lineEnd++;
    }

    let position = lineStart;

    while (position < lineEnd) {
      if (raw[position] !== "[") {
        position++;
        continue;
      }

      const scanned = scanOpeningTag(
        raw,
        position,
        lineEnd,
        lastQuotationClose,
        lastClosingBracket
      );

      if (!scanned.end) {
        position = Math.max(position + 1, scanned.resume);
        continue;
      }

      // Only valid, non-overlapping openings are handed to the full parser.
      // Their total length is bounded by the input length.
      const opening = raw.slice(position, scanned.end);
      const parsed = parseBBCodeTag(opening, 0, opening.length);

      if (parsed && !parsed.closing && parsed.tag === tag) {
        candidates.push({
          index: candidates.length,
          start: position,
          length: opening.length,
          opening,
        });
      }

      position = scanned.end;
    }

    if (lineEnd >= raw.length) {
      break;
    }

    lineStart =
      raw[lineEnd] === "\r" && raw[lineEnd + 1] === "\n"
        ? lineEnd + 2
        : lineEnd + 1;
  }

  return candidates;
}

/** Mark candidates without normalizing their original attributes. */
export function markBBCodeTags(raw, tag, attribute, prefix, onlyIndex = null) {
  if (!NAME_PATTERN.test(attribute) || !/^[a-z0-9]+$/.test(prefix)) {
    throw new Error("Invalid BBCode marker");
  }

  const candidates = scanBBCodeTags(raw, tag);

  const parts = [];
  let cursor = 0;

  for (const candidate of candidates) {
    if (onlyIndex !== null && candidate.index !== onlyIndex) {
      continue;
    }

    parts.push(
      raw.slice(cursor, candidate.start),
      candidate.opening.slice(0, -1),
      ` ${attribute}=${prefix}-${candidate.index}]`
    );
    cursor = candidate.start + candidate.length;
  }

  parts.push(raw.slice(cursor));
  return parts.join("");
}

/** Rewrite one previously selected opening tag; null removes an attribute. */
export function rewriteBBCodeTag(raw, tag, index, expectedOpening, changes) {
  const candidate = scanBBCodeTags(raw, tag)[index];

  if (!candidate || candidate.opening !== expectedOpening) {
    throw new Error("BBCode target changed");
  }

  const parsed = parseBBCodeTag(candidate.opening, 0, candidate.opening.length);
  const attributes = new Map(Object.entries(parsed.attrs));
  const requestedChanges = new Map();

  for (const [name, value] of Object.entries(changes)) {
    if (name === "_default") {
      throw new Error("Rewriting default BBCode attributes is not supported");
    }
    if (!NAME_PATTERN.test(name)) {
      throw new Error("Invalid BBCode attribute name");
    }
    if (
      value !== null &&
      !["string", "number", "boolean"].includes(typeof value)
    ) {
      throw new Error("BBCode attribute values must be scalar or null");
    }
    if (value !== null && /[\r\n]/.test(String(value))) {
      throw new Error("BBCode attribute values must stay on one line");
    }

    const renderedName = renderedAttributeName(name);
    if (
      requestedChanges.has(renderedName) &&
      requestedChanges.get(renderedName) !== value
    ) {
      throw new Error(
        "Conflicting BBCode values for the same rendered attribute"
      );
    }
    requestedChanges.set(renderedName, value);
  }

  // Remove every original spelling that renders to a changed data-* key,
  // including Recurrence, recurrence, recurrenceUntil and recurrence-until.
  // Reinsert non-null values using one canonical (dash-case) spelling.
  const resolvedChanges = {};
  for (const name of Object.keys(parsed.attrs)) {
    if (
      name !== "_default" &&
      requestedChanges.has(renderedAttributeName(name))
    ) {
      resolvedChanges[name] = null;
    }
  }
  for (const [name, value] of requestedChanges) {
    if (value !== null) {
      resolvedChanges[name] = value;
    }
  }

  for (const [name, value] of Object.entries(resolvedChanges)) {
    if (value === null) {
      attributes.delete(name);
    } else {
      attributes.set(name, String(value));
    }
  }

  const opening = rewriteOpening(candidate.opening, resolvedChanges);
  const roundTrip = parseBBCodeTag(opening, 0, opening.length);

  if (
    !roundTrip ||
    roundTrip.tag !== tag ||
    roundTrip.length !== opening.length ||
    !sameAttributes(attributes, roundTrip.attrs)
  ) {
    throw new Error(
      "BBCode attributes cannot be serialized without changing their values"
    );
  }

  return spliceOpening(raw, candidate, opening);
}

function sameAttributes(expected, actual) {
  return (
    expected.size === Object.keys(actual).length &&
    [...expected].every(
      ([name, value]) => Object.hasOwn(actual, name) && actual[name] === value
    )
  );
}

/** Change only requested attributes; leave every other token byte-for-byte intact. */
function rewriteOpening(original, changes) {
  // The default [tag=value] form needs a separate edit operation. Never
  // silently append it as though it were a named attribute.
  if (Object.hasOwn(changes, "_default")) {
    throw new Error("Rewriting default BBCode attributes is not supported");
  }

  const { headEnd, attributes } = bbCodeAttributeTokens(original);
  const head = original.slice(0, headEnd);
  let result = head;
  let cursor = headEnd;
  let removedSinceLastKept = false;

  for (const { name, start, end } of attributes) {
    if (!Object.hasOwn(changes, name)) {
      const separator = original.slice(cursor, start);
      // Keep original adjacency if both tokens survive; insert a boundary
      // only where removing another attribute would glue tokens together.
      result +=
        separator || (result === head || removedSinceLastKept ? " " : "");
      result += original.slice(start, end);
      removedSinceLastKept = false;
    } else {
      removedSinceLastKept = true;
    }
    cursor = end;
  }

  // Preserve pre-] whitespace, then append the requested attributes.
  result += original.slice(cursor, -1);
  for (const [name, value] of Object.entries(changes)) {
    if (value !== null) {
      result +=
        value === "" ? ` ${name}` : serializeBBCodeAttr(String(value), name);
    }
  }

  return `${result}]`;
}

function spliceOpening(raw, candidate, opening) {
  return (
    raw.slice(0, candidate.start) +
    opening +
    raw.slice(candidate.start + candidate.length)
  );
}
