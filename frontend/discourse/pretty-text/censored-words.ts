/**
 * A censored word, as a one-entry object that maps the source of a regular
 * expression to its options. The expression captures the word in a group.
 */
export type CensoredWord = Record<string, { case_sensitive: boolean }>;

/**
 * A half-open character span `[start, end)` consumed by a censored word match.
 */
export interface CensoredRange {
  start: number;
  end: number;
}

const MASK_CHAR = String.fromCharCode(9632);

/**
 * Replaces each character inside the given ranges with `replacementLetter`.
 *
 * @param text - The original text.
 * @param ranges - Sorted non-overlapping or touching `[start, end)` spans.
 * @param replacementLetter - The string that replaces each masked character.
 * @returns The masked text.
 */
export function applyCensoredRanges(
  text: string,
  ranges: readonly CensoredRange[] | null | undefined,
  replacementLetter = "&#9632;"
): string {
  if (!ranges?.length) {
    return text;
  }

  const parts: string[] = [];
  let lastPos = 0;

  for (const { start, end } of ranges) {
    if (start > lastPos) {
      parts.push(text.slice(lastPos, start));
    }
    if (end > lastPos) {
      const clampedStart = Math.max(start, lastPos);
      parts.push(replacementLetter.repeat(end - clampedStart));
      lastPos = end;
    }
  }

  parts.push(text.slice(lastPos));
  return parts.join("");
}

function normalizeRanges(ranges: CensoredRange[]): CensoredRange[] {
  if (ranges.length <= 1) {
    return ranges;
  }

  ranges.sort((a, b) => a.start - b.start || a.end - b.end);
  const merged: CensoredRange[] = [ranges[0]];
  for (let i = 1; i < ranges.length; i++) {
    const range = ranges[i];
    const prev = merged[merged.length - 1];
    if (range.start < prev.end) {
      if (range.end > prev.end) {
        prev.end = range.end;
      }
    } else {
      merged.push(range);
    }
  }

  return merged;
}

/**
 * Builds a function that returns the consumed `[start, end)` spans matched by
 * the given censored word expressions.
 *
 * Adjacent matches remain distinct ranges, while overlapping matches merge.
 *
 * @param regexpList - The censored words.
 * @returns A function returning sorted consumed spans for a text.
 */
export function censorRangesFn(
  regexpList: CensoredWord[] | null | undefined
): (text: string) => CensoredRange[] {
  if (regexpList?.length) {
    const censorRegexps = regexpList.map((entry) => {
      const [regexp, options] = Object.entries(entry)[0];
      return new RegExp(regexp, options.case_sensitive ? "gud" : "guid");
    });

    return function (text: string): CensoredRange[] {
      const ranges: CensoredRange[] = [];
      let masked = text;

      censorRegexps.forEach((censorRegexp) => {
        censorRegexp.lastIndex = 0;
        const passRanges: CensoredRange[] = [];
        let match = censorRegexp.exec(masked);

        while (match) {
          const indices = match.indices;
          if (indices) {
            for (let i = 1; i < match.length; i++) {
              const captured = match[i];
              const span = indices[i];
              if (typeof captured === "string" && span) {
                if (span[1] > span[0]) {
                  passRanges.push({ start: span[0], end: span[1] });
                }
                break;
              }
            }
          }

          if (match[0].length === 0) {
            const cp =
              match.index < masked.length
                ? masked.codePointAt(match.index)
                : undefined;
            const nextIdx =
              match.index + (cp !== undefined && cp > 0xffff ? 2 : 1);
            if (nextIdx > masked.length) {
              break;
            }
            censorRegexp.lastIndex = nextIdx;
          }

          match = censorRegexp.exec(masked);
        }

        if (passRanges.length > 0) {
          const normalizedPass = normalizeRanges(passRanges);
          for (const range of normalizedPass) {
            ranges.push(range);
          }
          masked = applyCensoredRanges(masked, normalizedPass, MASK_CHAR);
        }
      });

      return normalizeRanges(ranges);
    };
  }

  return function () {
    return [];
  };
}

/**
 * Builds a function that censors the given words in a text.
 *
 * Each letter of a censored word is replaced with the replacement letter.
 *
 * @param regexpList - The censored words. When empty or missing, the returned
 *   function returns the text unchanged.
 * @param replacementLetter - The HTML that replaces each letter.
 * @returns A function that returns the censored text.
 */
export function censorFn(
  regexpList: CensoredWord[] | null | undefined,
  replacementLetter = "&#9632;"
): (text: string) => string {
  if (regexpList?.length) {
    const findRanges = censorRangesFn(regexpList);

    return function (text: string) {
      return applyCensoredRanges(text, findRanges(text), replacementLetter);
    };
  }

  return function (t: string) {
    return t;
  };
}

/**
 * Censors the given words in a text.
 *
 * @param text - The text to censor.
 * @param censoredRegexp - The censored words.
 * @param replacementLetter - The HTML that replaces each letter.
 * @returns The censored text.
 */
export function censor(
  text: string,
  censoredRegexp: CensoredWord[] | null | undefined,
  replacementLetter?: string
): string {
  return censorFn(censoredRegexp, replacementLetter)(text);
}
