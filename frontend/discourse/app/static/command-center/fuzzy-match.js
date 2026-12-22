export const MATCH_TIER = {
  PARTIAL: 1,
  WORD: 2,
  DIRECT: 3,
};

const COMBINING_MARKS_REGEX = /[\u0300-\u036f]/g;
const HAS_COMBINING_MARKS_REGEX = /[\u0300-\u036f]/;

function foldForMatch(text) {
  if (!text) {
    return { folded: "", indexMap: [] };
  }

  let folded = "";
  const indexMap = [];

  for (let i = 0; i < text.length; ) {
    const codePoint = text.codePointAt(i);
    const charLen = codePoint > 0xffff ? 2 : 1;
    const origChar = text.slice(i, i + charLen);

    // Attach pre-existing combining marks to the preceding character span so highlights cover the full glyph.
    if (
      HAS_COMBINING_MARKS_REGEX.test(origChar) &&
      origChar.replace(COMBINING_MARKS_REGEX, "") === ""
    ) {
      if (indexMap.length > 0) {
        indexMap[indexMap.length - 1][1] = i + charLen;
      }
      i += charLen;
      continue;
    }

    const decomposed = origChar
      .normalize("NFD")
      .replace(COMBINING_MARKS_REGEX, "")
      .toLowerCase();

    for (let j = 0; j < decomposed.length; j++) {
      folded += decomposed[j];
      indexMap.push([i, i + charLen]);
    }

    i += charLen;
  }

  return { folded, indexMap };
}

function mapFoldedRanges(ranges, indexMap) {
  return mergeRanges(
    ranges
      .map(([start, end]) => {
        if (end <= start || start < 0 || end > indexMap.length) {
          return null;
        }
        return [indexMap[start][0], indexMap[end - 1][1]];
      })
      .filter(Boolean)
  );
}

/**
 * Merges overlapping or adjacent half-open [start, end) ranges.
 *
 * @param {Array<[number, number]>} ranges
 * @returns {Array<[number, number]>}
 */
export function mergeRanges(ranges) {
  if (!ranges?.length) {
    return [];
  }

  const sorted = [...ranges].sort((a, b) => a[0] - b[0] || a[1] - b[1]);
  const merged = [[sorted[0][0], sorted[0][1]]];

  for (let i = 1; i < sorted.length; i++) {
    const [start, end] = sorted[i];
    const last = merged[merged.length - 1];

    if (start <= last[1]) {
      last[1] = Math.max(last[1], end);
    } else {
      merged.push([start, end]);
    }
  }

  return merged;
}

/**
 * Matches a query string against text with fuzzy ranking and returns matched character ranges.
 *
 * @param {string} query
 * @param {string} text
 * @param {{ allowSubsequence?: boolean }} [options]
 * @returns {{ score: number, ranges: Array<[number, number]> } | null}
 */
function applyFoldPenalty(match, rawQueryLower, text) {
  if (!match || !rawQueryLower) {
    return match;
  }

  const matchedRaw = match.ranges
    .map(([start, end]) => text.slice(start, end))
    .join("")
    .toLowerCase();

  if (matchedRaw.normalize("NFC") === rawQueryLower.normalize("NFC")) {
    return match;
  }

  return {
    ...match,
    score: Math.max(match.score - 15, 1),
  };
}

export function fuzzyMatch(query, text, { allowSubsequence = true } = {}) {
  const rawTrimmed = query?.trim();
  if (!rawTrimmed) {
    return { score: 1, ranges: [], matchType: "exact" };
  }

  const { folded: normalizedQuery } = foldForMatch(rawTrimmed);
  if (!normalizedQuery) {
    return null;
  }

  if (!text) {
    return null;
  }

  const { folded: textLower, indexMap } = foldForMatch(text);
  if (!textLower) {
    return null;
  }

  const rawQueryLower = rawTrimmed.toLowerCase();
  const lengthPenalty = Math.min(textLower.length * 0.1, 50);
  if (textLower === normalizedQuery) {
    return applyFoldPenalty(
      { score: 1000, ranges: [[0, text.length]], matchType: "exact" },
      rawQueryLower,
      text
    );
  }

  if (textLower.startsWith(normalizedQuery)) {
    return applyFoldPenalty(
      {
        score: 850 - lengthPenalty,
        ranges: mapFoldedRanges([[0, normalizedQuery.length]], indexMap),
        matchType: "prefix",
      },
      rawQueryLower,
      text
    );
  }

  const boundaryIndex = findWordBoundarySubstring(textLower, normalizedQuery);
  if (boundaryIndex !== -1) {
    return applyFoldPenalty(
      {
        score: 700 - boundaryIndex * 0.5 - lengthPenalty,
        ranges: mapFoldedRanges(
          [[boundaryIndex, boundaryIndex + normalizedQuery.length]],
          indexMap
        ),
        matchType: "boundary",
      },
      rawQueryLower,
      text
    );
  }

  const substringIndex = textLower.indexOf(normalizedQuery);
  if (substringIndex !== -1) {
    return applyFoldPenalty(
      {
        score: 550 - substringIndex * 0.5 - lengthPenalty,
        ranges: mapFoldedRanges(
          [[substringIndex, substringIndex + normalizedQuery.length]],
          indexMap
        ),
        matchType: "substring",
      },
      rawQueryLower,
      text
    );
  }

  if (!allowSubsequence) {
    return null;
  }

  const indices = findWordAnchoredSubsequence(textLower, normalizedQuery);
  if (!indices) {
    return null;
  }

  let score = 200;
  let consecutive = 0;
  let boundaryMatches = 0;

  for (let i = 0; i < indices.length; i++) {
    const pos = indices[i];
    if (i > 0 && pos === indices[i - 1] + 1) {
      consecutive++;
      score += 18 + consecutive * 4;
    } else {
      consecutive = 0;
      if (i > 0) {
        score -= Math.min(pos - indices[i - 1], 10);
      }
    }

    if (isWordBoundary(textLower, pos)) {
      boundaryMatches++;
      score += 25;
    }
  }

  if (boundaryMatches === indices.length) {
    score += 120;
  }

  score -= textLower.length * 0.15;

  return applyFoldPenalty(
    {
      score: Math.max(score, 1),
      ranges: mapFoldedRanges(indicesToRanges(indices), indexMap),
      matchType: "subsequence",
    },
    rawQueryLower,
    text
  );
}

/**
 * Splits text into plain and highlighted segments based on [start, end) ranges.
 *
 * @param {string} text
 * @param {Array<[number, number]>} ranges
 * @returns {Array<{ text: string, match: boolean }>}
 */
export function highlightSegments(text, ranges) {
  if (!text) {
    return [];
  }

  if (!ranges?.length) {
    return [{ text, match: false }];
  }

  const merged = mergeRanges(ranges);
  const segments = [];
  let cursor = 0;

  for (const [start, end] of merged) {
    if (start > cursor) {
      segments.push({ text: text.slice(cursor, start), match: false });
    }
    if (end > start) {
      segments.push({ text: text.slice(start, end), match: true });
    }
    cursor = Math.max(cursor, end);
  }

  if (cursor < text.length) {
    segments.push({ text: text.slice(cursor), match: false });
  }

  return segments;
}

function isDirectMatchType(matchType) {
  return matchType === "exact" || matchType === "prefix";
}

function isWordMatchType(matchType) {
  return isDirectMatchType(matchType) || matchType === "boundary";
}

/**
 * Scores a command item against a multi-token query across label, subtitle, and keywords.
 *
 * @param {{ label?: string, subtitle?: string, keywords?: string | string[] }} item
 * @param {string} query
 * @returns {{ score: number, labelRanges: Array<[number, number]>, matchTier: number } | null}
 */
export function scoreCommandItem(item, query) {
  const trimmed = query?.trim();
  if (!trimmed) {
    return { score: 0, labelRanges: [], matchTier: 0 };
  }

  const tokens = trimmed.split(/\s+/).filter(Boolean);
  const label = item.label || "";
  const leafSeparatorIndex = label.lastIndexOf(" › ");
  const leafLabel =
    leafSeparatorIndex !== -1
      ? label.slice(leafSeparatorIndex + 3).trim()
      : null;
  const keywordsText = Array.isArray(item.keywords)
    ? item.keywords.join(" ")
    : item.keywords || "";

  let totalScore = 0;
  let matchTier = MATCH_TIER.DIRECT;
  const labelRanges = [];

  for (const token of tokens) {
    const labelMatch = fuzzyMatch(token, label);
    const leafMatch = leafLabel
      ? fuzzyMatch(token, leafLabel, { allowSubsequence: false })
      : null;
    const subtitleMatch = fuzzyMatch(token, item.subtitle || "", {
      allowSubsequence: false,
    });
    const keywordsMatch = fuzzyMatch(token, keywordsText, {
      allowSubsequence: false,
    });

    let bestScore = 0;

    if (labelMatch) {
      bestScore = Math.max(bestScore, labelMatch.score * 3);
      labelRanges.push(...labelMatch.ranges);
    }

    if (subtitleMatch) {
      bestScore = Math.max(bestScore, subtitleMatch.score * 1.5);
    }

    if (keywordsMatch) {
      bestScore = Math.max(bestScore, keywordsMatch.score);
    }

    if (bestScore === 0) {
      return null;
    }

    let tokenTier = MATCH_TIER.PARTIAL;
    if (
      isDirectMatchType(labelMatch?.matchType) ||
      isDirectMatchType(leafMatch?.matchType)
    ) {
      tokenTier = MATCH_TIER.DIRECT;
    } else if (
      labelMatch?.matchType === "boundary" ||
      isWordMatchType(subtitleMatch?.matchType)
    ) {
      tokenTier = MATCH_TIER.WORD;
    }

    matchTier = Math.min(matchTier, tokenTier);
    totalScore += bestScore;
  }

  if (tokens.length > 1) {
    const fullLabelMatch = fuzzyMatch(trimmed, label, {
      allowSubsequence: false,
    });
    const fullLeafMatch = leafLabel
      ? fuzzyMatch(trimmed, leafLabel, { allowSubsequence: false })
      : null;
    if (
      isDirectMatchType(fullLabelMatch?.matchType) ||
      isDirectMatchType(fullLeafMatch?.matchType)
    ) {
      matchTier = MATCH_TIER.DIRECT;
    }
  }

  return {
    score: totalScore / tokens.length,
    labelRanges: mergeRanges(labelRanges),
    matchTier,
  };
}

function isWordBoundary(text, index) {
  if (index === 0) {
    return true;
  }

  const prev = text[index - 1];
  return /[\s\-_\/.›:@]/.test(prev);
}

function findWordBoundarySubstring(text, query) {
  let index = text.indexOf(query);
  while (index !== -1) {
    if (isWordBoundary(text, index)) {
      return index;
    }
    index = text.indexOf(query, index + 1);
  }
  return -1;
}

function findWordAnchoredSubsequence(textLower, normalizedQuery) {
  for (let start = 0; start < textLower.length; start++) {
    if (
      textLower[start] !== normalizedQuery[0] ||
      !isWordBoundary(textLower, start)
    ) {
      continue;
    }

    const indices = [start];
    let queryIndex = 1;
    let crossedWordBoundary = false;

    for (
      let pos = start + 1;
      pos < textLower.length && queryIndex < normalizedQuery.length;
      pos++
    ) {
      const atBoundary = isWordBoundary(textLower, pos);
      if (atBoundary) {
        crossedWordBoundary = true;
      }

      if (
        textLower[pos] === normalizedQuery[queryIndex] &&
        (!crossedWordBoundary || atBoundary)
      ) {
        indices.push(pos);
        queryIndex++;
        crossedWordBoundary = false;
      }
    }

    if (queryIndex === normalizedQuery.length) {
      return indices;
    }
  }

  return null;
}

function indicesToRanges(indices) {
  if (!indices.length) {
    return [];
  }

  const ranges = [];
  let start = indices[0];
  let end = start + 1;

  for (let i = 1; i < indices.length; i++) {
    if (indices[i] === end) {
      end++;
    } else {
      ranges.push([start, end]);
      start = indices[i];
      end = start + 1;
    }
  }

  ranges.push([start, end]);
  return ranges;
}
