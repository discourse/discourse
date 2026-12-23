import { diffHunks } from "./diff-hunks.js";

function replacements(before, after) {
  return diffHunks(before, after).map(({ start, end, newStart, newEnd }) => ({
    start,
    end,
    lines: after.slice(newStart, newEnd),
  }));
}

// Lines rewritten one for one are kept or dropped independently.
function splitPairedLines(replacement) {
  const { start, end, lines } = replacement;
  return end - start === lines.length
    ? lines.map((line, i) => ({
        start: start + i,
        end: start + i + 1,
        lines: [line],
      }))
    : [replacement];
}

function overlaps(a, b) {
  return (
    (a.start < b.end && b.start < a.end) ||
    (a.start === b.start && a.end === b.end)
  );
}

function touches(a, b) {
  return a.start <= b.end && b.start <= a.end;
}

function applyReplacements(lines, changes) {
  const result = [];
  let cursor = 0;

  for (const change of changes.sort(
    (a, b) => a.start - b.start || a.end - b.end
  )) {
    result.push(...lines.slice(cursor, change.start), ...change.lines);
    cursor = change.end;
  }

  return [...result, ...lines.slice(cursor)].join("\n");
}

/**
 * Undoes how the rich editor rewrites markdown it didn't change. Serializing a
 * document normalizes all of it, so one edited word would otherwise suggest
 * changes throughout the post.
 *
 * @param {object} options
 * @param {string} options.source The markdown the editor opened.
 * @param {string} options.edited The serialized document, with the edits.
 * @param {(markdown: string) => string} options.normalize Parses and serializes markdown.
 * @param {string} options.normalizedSource `normalize(source)`, as it is reused for every edit.
 * @returns {string}
 */
export default function keepSourceFormatting({
  source,
  edited,
  normalize,
  normalizedSource,
}) {
  if (edited === normalizedSource) {
    return source;
  }

  const base = normalizedSource.split("\n");
  const edits = replacements(base, edited.split("\n"));
  const formatting = replacements(base, source.split("\n")).flatMap(
    splitPairedLines
  );
  if (formatting.length === 0) {
    return edited;
  }

  const expected = normalize(edited);
  // Formatting right beside an edit can change what the edit means.
  for (const conflicts of [overlaps, touches]) {
    const merged = applyReplacements(base, [
      ...edits,
      ...formatting.filter(
        (change) => !edits.some((edit) => conflicts(change, edit))
      ),
    ]);

    if (normalize(merged) === expected) {
      return merged;
    }
  }

  return edited;
}
