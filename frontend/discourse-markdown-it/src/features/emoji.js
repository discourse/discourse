import { censorRangesFn } from "pretty-text/censored-words";
import { buildEmojiUrl, isCustomEmoji } from "pretty-text/emoji";
import { translations } from "pretty-text/emoji/data";

const MAX_NAME_LENGTH = 60;
const ZERO_WIDTH_SPACE = 0x200b;

function isValidEmojiPrecedingChar(charCode, state) {
  // Check common cases first (space/punct), then rare zero-width space
  return (
    state.md.utils.isSpace(charCode) ||
    state.md.utils.isPunctChar(String.fromCharCode(charCode)) ||
    charCode === ZERO_WIDTH_SPACE
  );
}

let translationTree = null;

export function resetTranslationTree() {
  translationTree = null;
}

// This allows us to efficiently search for aliases
// We build a data structure that allows us to quickly
// search through our N next chars to see if any match
// one of our alias emojis.
function buildTranslationTree(customEmojiTranslation) {
  let tree = [];
  let lastNode;

  const allTranslations = Object.assign(
    {},
    translations,
    customEmojiTranslation || {}
  );

  Object.keys(allTranslations).forEach((key) => {
    let node = tree;

    for (let i = 0; i < key.length; i++) {
      let code = key.charCodeAt(i);
      let found = false;

      for (let j = 0; j < node.length; j++) {
        if (node[j][0] === code) {
          node = node[j][1];
          found = true;
          break;
        }
      }

      if (!found) {
        // code, children, value
        let tmp = [code, []];
        node.push(tmp);
        lastNode = tmp;
        node = tmp[1];
      }
    }

    lastNode[2] = allTranslations[key];
  });

  return tree;
}

function imageFor(code, opts) {
  code = code.toLowerCase();
  const url = buildEmojiUrl(code, opts);
  if (url) {
    const title = `:${code}:`;
    const classes = isCustomEmoji(code, opts) ? "emoji emoji-custom" : "emoji";
    return { url, title, classes };
  }
}

function getEmojiName(content, pos, state, inlineEmoji) {
  if (content.charCodeAt(pos) !== 58) {
    return;
  }

  if (pos > 0) {
    let prev = content.charCodeAt(pos - 1);
    if (!inlineEmoji && !isValidEmojiPrecedingChar(prev, state)) {
      return;
    }
  }

  pos++;
  if (content.charCodeAt(pos) === 58) {
    return;
  }

  let length = 0;
  while (length < MAX_NAME_LENGTH) {
    length++;

    if (content.charCodeAt(pos + length) === 58) {
      // check for t2-t6
      if (content.slice(pos + length + 1, pos + length + 4).match(/t[2-6]:/)) {
        length += 3;
      }
      break;
    }

    if (pos + length > content.length) {
      return;
    }
  }

  if (length === MAX_NAME_LENGTH) {
    return;
  }

  return content.slice(pos, pos + length);
}

function buildEmojiToken(info, state) {
  let token = new state.Token("emoji", "img", 0);
  token.attrs = [
    ["src", info.url],
    ["title", info.title],
    ["class", info.classes],
    ["alt", info.title],
    ["loading", "lazy"],
    ["width", "20"],
    ["height", "20"],
  ];

  return token;
}

function getEmojiTranslation(content, pos, state, customEmojiTranslation) {
  translationTree =
    translationTree || buildTranslationTree(customEmojiTranslation);

  let t = translationTree;
  let start = pos;
  let found = null;

  while (t.length > 0 && pos < content.length) {
    let matched = false;
    let code = content.charCodeAt(pos);

    for (let i = 0; i < t.length; i++) {
      if (t[i][0] === code) {
        matched = true;
        found = t[i][2];
        t = t[i][1];
        break;
      }
    }

    if (!matched) {
      return;
    }

    pos++;
  }

  if (!found) {
    return;
  }

  // quick boundary check
  if (start > 0) {
    let leading = content.charAt(start - 1);
    if (!isValidEmojiPrecedingChar(leading.charCodeAt(0), state)) {
      return;
    }
  }

  // check trailing for punct or space
  if (pos < content.length) {
    let trailing = content.charCodeAt(pos);
    if (!state.md.utils.isSpace(trailing)) {
      return;
    }
  }

  return { pos, name: found };
}

function matchEmojiAt(
  content,
  pos,
  state,
  enableShortcuts,
  inlineEmoji,
  customEmojiTranslation
) {
  const name = getEmojiName(content, pos, state, inlineEmoji);

  if (name) {
    const info = imageFor(name, state.md.options.discourse);
    if (info) {
      return { info, offset: name.length + 2 };
    }
  }

  if (enableShortcuts) {
    // handle aliases (note: we can't do this in inline cause ; is not a split point)
    const translation = getEmojiTranslation(
      content,
      pos,
      state,
      customEmojiTranslation
    );

    if (translation) {
      const info = imageFor(translation.name, state.md.options.discourse);
      if (info) {
        return { info, offset: translation.pos - pos };
      }
    }
  }

  return null;
}

function findCensoredRanges(
  content,
  censor,
  state,
  enableShortcuts,
  inlineEmoji,
  customEmojiTranslation
) {
  if (!censor) {
    return null;
  }

  const ranges = [];
  let segStart = 0;

  const scanSegment = (segEnd) => {
    if (segEnd <= segStart) {
      return;
    }

    const segment = content.slice(segStart, segEnd);
    const segmentRanges = censor(segment);
    for (const { start, end } of segmentRanges) {
      ranges.push({ start: segStart + start, end: segStart + end });
    }
  };

  for (let i = 0; i < content.length - 1; i++) {
    const match = matchEmojiAt(
      content,
      i,
      state,
      enableShortcuts,
      inlineEmoji,
      customEmojiTranslation
    );

    if (match) {
      scanSegment(i);
      segStart = i + match.offset;
      i += match.offset - 1;
    }
  }

  scanSegment(content.length);

  return ranges.length > 0 ? ranges : null;
}

function stripDeniedEmojis(
  content,
  emojiDenyList,
  { censoredRanges = null, trackIndexMap = false } = {}
) {
  if (!content || !emojiDenyList?.length) {
    return { content, indexMap: null, censoredRanges };
  }

  let stripped = content;
  let indexMap = null;
  let currentRanges = censoredRanges;

  for (const emoji of emojiDenyList) {
    const token = `:${emoji}:`;
    let idx = stripped.indexOf(token);
    if (idx === -1) {
      continue;
    }

    if (trackIndexMap && !indexMap) {
      indexMap = Array.from({ length: stripped.length }, (_, k) => k);
    }

    const tokenLen = token.length;
    const parts = [];
    const nextMap = indexMap ? [] : null;
    const nextRanges = currentRanges?.length ? [] : null;
    let lastPos = 0;
    let cIdx = 0;
    let delta = 0;

    while (idx !== -1) {
      const tokenEnd = idx + tokenLen;

      if (nextRanges) {
        while (cIdx < currentRanges.length && currentRanges[cIdx].end <= idx) {
          nextRanges.push({
            start: currentRanges[cIdx].start + delta,
            end: currentRanges[cIdx].end + delta,
          });
          cIdx++;
        }

        while (
          cIdx < currentRanges.length &&
          currentRanges[cIdx].start < tokenEnd
        ) {
          const range = currentRanges[cIdx];
          if (range.start < idx) {
            nextRanges.push({
              start: range.start + delta,
              end: idx + delta,
            });
          }
          if (range.end > tokenEnd) {
            currentRanges[cIdx] = { start: tokenEnd, end: range.end };
            break;
          }
          cIdx++;
        }
      }

      parts.push(stripped.slice(lastPos, idx));
      if (nextMap) {
        for (let k = lastPos; k < idx; k++) {
          nextMap.push(indexMap[k]);
        }
      }

      lastPos = tokenEnd;
      delta -= tokenLen;
      idx = stripped.indexOf(token, lastPos);
    }

    if (nextRanges) {
      while (cIdx < currentRanges.length) {
        nextRanges.push({
          start: currentRanges[cIdx].start + delta,
          end: currentRanges[cIdx].end + delta,
        });
        cIdx++;
      }
      currentRanges = nextRanges;
    }

    parts.push(stripped.slice(lastPos));
    if (nextMap) {
      for (let k = lastPos; k < stripped.length; k++) {
        nextMap.push(indexMap[k]);
      }
    }

    stripped = parts.join("");
    indexMap = nextMap;
  }

  return { content: stripped, indexMap, censoredRanges: currentRanges };
}

function findCensoredRangesWithDenyList(
  content,
  censor,
  state,
  enableShortcuts,
  inlineEmoji,
  customEmojiTranslation,
  emojiDenyList
) {
  if (!censor) {
    return null;
  }

  const { content: stripped, indexMap } = stripDeniedEmojis(
    content,
    emojiDenyList,
    { trackIndexMap: true }
  );

  if (!indexMap) {
    return findCensoredRanges(
      content,
      censor,
      state,
      enableShortcuts,
      inlineEmoji,
      customEmojiTranslation
    );
  }

  const strippedRanges = findCensoredRanges(
    stripped,
    censor,
    state,
    enableShortcuts,
    inlineEmoji,
    customEmojiTranslation
  );
  if (!strippedRanges) {
    return null;
  }

  const mappedRanges = [];
  for (const { start, end } of strippedRanges) {
    let runStart = indexMap[start];
    let runEnd = runStart + 1;
    for (let k = start + 1; k < end; k++) {
      const origIdx = indexMap[k];
      if (origIdx === runEnd) {
        runEnd++;
      } else {
        mappedRanges.push({ start: runStart, end: runEnd });
        runStart = origIdx;
        runEnd = origIdx + 1;
      }
    }
    mappedRanges.push({ start: runStart, end: runEnd });
  }

  return mappedRanges;
}

const MAX_FINITE_LOOKAHEAD_LEN = 1024;
const STICKY_PREFIX_LIMIT = 64;

function isHexDigit(ch) {
  return (
    (ch >= "0" && ch <= "9") ||
    (ch >= "a" && ch <= "f") ||
    (ch >= "A" && ch <= "F")
  );
}

function isHex4(source, startIdx) {
  return (
    startIdx + 3 < source.length &&
    isHexDigit(source[startIdx]) &&
    isHexDigit(source[startIdx + 1]) &&
    isHexDigit(source[startIdx + 2]) &&
    isHexDigit(source[startIdx + 3])
  );
}

function isAsciiLetter(ch) {
  return (ch >= "a" && ch <= "z") || (ch >= "A" && ch <= "Z");
}

function overlapsCensoredRange(censoredRanges, start, end) {
  if (!censoredRanges || start > end) {
    return false;
  }
  let lo = 0;
  let hi = censoredRanges.length - 1;
  while (lo <= hi) {
    const mid = Math.floor((lo + hi) / 2);
    const range = censoredRanges[mid];
    if (range.end <= start) {
      lo = mid + 1;
    } else if (range.start >= end) {
      hi = mid - 1;
    } else {
      return true;
    }
  }
  return false;
}

function pushCapturedMatch(match, out, censoredRanges = null) {
  const captured = match[1];
  const span = match.indices?.[1];
  if (
    captured !== undefined &&
    span &&
    !overlapsCensoredRange(censoredRanges, span[0], span[1])
  ) {
    out.push({
      start: span[0],
      end: span[1],
    });
  }
}

function skipCharClass(source, startIdx) {
  let i = startIdx + 1;
  while (i < source.length && source[i] !== "]") {
    i += source[i] === "\\" ? 2 : 1;
  }
  return i < source.length ? i + 1 : source.length;
}

function findMatchingParen(source, openIdx) {
  let depth = 0;
  for (let i = openIdx; i < source.length; i++) {
    const ch = source[i];
    if (ch === "\\") {
      i++;
    } else if (ch === "[") {
      i = skipCharClass(source, i) - 1;
    } else if (ch === "(") {
      depth++;
    } else if (ch === ")") {
      depth--;
      if (depth === 0) {
        return i;
      }
    }
  }
  return -1;
}

function measureAssertionSequence(source, startIdx, direction, atBoundary) {
  const isBehind = direction === "behind";
  let i = startIdx;
  let branchAdvance = 0;
  let branchMaxReach = 0;
  let maxAdvance = 0;
  let maxReach = 0;
  let hasCapture = false;
  let isBranchStart = true;

  while (i < source.length && source[i] !== ")") {
    const ch = source[i];
    if (ch === "|") {
      if (branchAdvance > maxAdvance) {
        maxAdvance = branchAdvance;
      }
      if (branchMaxReach > maxReach) {
        maxReach = branchMaxReach;
      }
      branchAdvance = 0;
      branchMaxReach = 0;
      isBranchStart = true;
      i++;
      continue;
    }

    let atomAdvance;
    let atomReach;
    let atomHasCapture = false;

    if (ch === "\\") {
      const esc = source[i + 1];
      if (!esc) {
        return null;
      }
      if (esc === "b" || esc === "B") {
        atomAdvance = 0;
        atomReach = 1;
        i += 2;
      } else if (
        esc === "x" &&
        isHexDigit(source[i + 2]) &&
        isHexDigit(source[i + 3])
      ) {
        atomAdvance = 1;
        atomReach = 1;
        i += 4;
      } else if (esc === "u" && isHex4(source, i + 2)) {
        atomAdvance = 1;
        atomReach = 1;
        i += 6;
      } else if (esc === "c" && isAsciiLetter(source[i + 2])) {
        atomAdvance = 1;
        atomReach = 1;
        i += 3;
      } else if (
        esc === "0" &&
        !(source[i + 2] >= "0" && source[i + 2] <= "7")
      ) {
        atomAdvance = 1;
        atomReach = 1;
        i += 2;
      } else if (
        (esc >= "0" && esc <= "9") ||
        esc === "k" ||
        esc === "p" ||
        esc === "P" ||
        esc === "c"
      ) {
        return null;
      } else {
        atomAdvance = 1;
        atomReach = 1;
        i += 2;
      }
    } else if (ch === "[") {
      i = skipCharClass(source, i);
      atomAdvance = 1;
      atomReach = 1;
    } else if (ch === "$") {
      atomAdvance = 0;
      atomReach = isBehind ? 0 : 1;
      i++;
    } else if (ch === "^") {
      atomAdvance = 0;
      atomReach = isBehind ? 1 : 0;
      i++;
    } else if (ch === "(") {
      if (source[i + 1] === "?") {
        const kind = source[i + 2];
        if (kind === "=" || kind === "!") {
          if (isBehind) {
            return null;
          }
          const sub = measureAssertionSequence(source, i + 3, "ahead", true);
          if (!sub) {
            return null;
          }
          atomHasCapture = sub.hasCapture;
          atomAdvance = 0;
          atomReach = sub.maxReach;
          i = sub.endIdx;
        } else if (
          kind === "<" &&
          (source[i + 3] === "=" || source[i + 3] === "!")
        ) {
          if (!isBehind) {
            return null;
          }
          const sub = measureAssertionSequence(source, i + 4, "behind", true);
          if (!sub) {
            return null;
          }
          atomHasCapture = sub.hasCapture;
          atomAdvance = 0;
          atomReach = sub.maxReach;
          i = sub.endIdx;
        } else if (kind === ":") {
          const groupClose = findMatchingParen(source, i);
          if (groupClose === -1) {
            return null;
          }
          const afterGroup = source[groupClose + 1];
          const subAtBoundary = isBehind
            ? atBoundary &&
              isBranchStart &&
              afterGroup !== "*" &&
              afterGroup !== "+" &&
              afterGroup !== "?" &&
              afterGroup !== "{"
            : atBoundary && (afterGroup === ")" || afterGroup === "|");
          const sub = measureAssertionSequence(
            source,
            i + 3,
            direction,
            subAtBoundary
          );
          if (!sub) {
            return null;
          }
          atomHasCapture = sub.hasCapture;
          atomAdvance = sub.maxAdvance;
          atomReach = sub.maxReach;
          i = sub.endIdx;
        } else if (
          kind === "<" &&
          source[i + 3] !== "=" &&
          source[i + 3] !== "!"
        ) {
          const close = source.indexOf(">", i + 3);
          if (close === -1) {
            return null;
          }
          const sub = measureAssertionSequence(
            source,
            close + 1,
            direction,
            false
          );
          if (!sub) {
            return null;
          }
          atomHasCapture = true;
          atomAdvance = sub.maxAdvance;
          atomReach = sub.maxReach;
          i = sub.endIdx;
        } else {
          return null;
        }
      } else {
        const sub = measureAssertionSequence(source, i + 1, direction, false);
        if (!sub) {
          return null;
        }
        atomHasCapture = true;
        atomAdvance = sub.maxAdvance;
        atomReach = sub.maxReach;
        i = sub.endIdx;
      }
    } else if (ch === "*" || ch === "+" || ch === "?") {
      return null;
    } else {
      atomAdvance = 1;
      atomReach = 1;
      i++;
    }

    if (atomHasCapture) {
      hasCapture = true;
    }

    const q = source[i];
    if (q === "*" || q === "+") {
      let j = i + 1;
      if (source[j] === "?") {
        j++;
      }
      const canReduceUnbounded = isBehind
        ? atBoundary && isBranchStart && !atomHasCapture
        : atBoundary &&
          !atomHasCapture &&
          (source[j] === ")" || source[j] === "|");
      if (!canReduceUnbounded) {
        return null;
      }
      i = j;
      if (q === "*") {
        atomAdvance = 0;
        atomReach = 0;
      }
    } else if (q === "?") {
      i++;
      if (source[i] === "?") {
        i++;
      }
    } else if (q === "{") {
      let j = i + 1;
      let minDigits = "";
      while (j < source.length && source[j] >= "0" && source[j] <= "9") {
        minDigits += source[j++];
      }
      if (minDigits.length > 0 && (source[j] === "}" || source[j] === ",")) {
        let maxCount;
        let unbounded = false;
        if (source[j] === "}") {
          maxCount = Number(minDigits);
          j++;
        } else {
          j++;
          let maxDigits = "";
          while (j < source.length && source[j] >= "0" && source[j] <= "9") {
            maxDigits += source[j++];
          }
          if (source[j] !== "}") {
            return null;
          }
          if (maxDigits.length === 0) {
            unbounded = true;
            maxCount = Number(minDigits);
          } else {
            maxCount = Number(maxDigits);
          }
          j++;
        }
        if (source[j] === "?") {
          j++;
        }
        if (unbounded) {
          const canReduceUnbounded = isBehind
            ? atBoundary && isBranchStart && !atomHasCapture
            : atBoundary &&
              !atomHasCapture &&
              (source[j] === ")" || source[j] === "|");
          if (!canReduceUnbounded) {
            return null;
          }
        }
        i = j;
        if (maxCount === 0) {
          atomAdvance = 0;
          atomReach = 0;
        } else {
          atomReach = atomAdvance * (maxCount - 1) + atomReach;
          atomAdvance *= maxCount;
        }
      }
    }

    if (isBehind) {
      branchMaxReach = Math.max(branchMaxReach + atomAdvance, atomReach);
    } else if (branchAdvance + atomReach > branchMaxReach) {
      branchMaxReach = branchAdvance + atomReach;
    }
    branchAdvance += atomAdvance;
    isBranchStart = false;
    if (
      branchMaxReach > MAX_FINITE_LOOKAHEAD_LEN ||
      branchAdvance > MAX_FINITE_LOOKAHEAD_LEN
    ) {
      return null;
    }
  }

  if (i >= source.length || source[i] !== ")") {
    return null;
  }

  if (branchAdvance > maxAdvance) {
    maxAdvance = branchAdvance;
  }
  if (branchMaxReach > maxReach) {
    maxReach = branchMaxReach;
  }

  return { endIdx: i + 1, maxAdvance, maxReach, hasCapture };
}

function minConsumedSequence(source, startIdx, stopAtParen) {
  let i = startIdx;
  let branchMin = 0;
  let minAcrossBranches = Infinity;

  while (i < source.length && (!stopAtParen || source[i] !== ")")) {
    const ch = source[i];
    if (ch === "|") {
      if (branchMin < minAcrossBranches) {
        minAcrossBranches = branchMin;
      }
      branchMin = 0;
      i++;
      continue;
    }

    let atomMin;
    if (ch === "\\") {
      const esc = source[i + 1];
      if (!esc) {
        return null;
      }
      if (esc === "b" || esc === "B") {
        atomMin = 0;
        i += 2;
      } else if (
        esc === "0" &&
        !(source[i + 2] >= "0" && source[i + 2] <= "7")
      ) {
        atomMin = 1;
        i += 2;
      } else if (esc >= "0" && esc <= "9") {
        return null;
      } else if (esc === "k" && source[i + 2] === "<") {
        const close = source.indexOf(">", i + 3);
        if (close === -1) {
          return null;
        }
        atomMin = 0;
        i = close + 1;
      } else if (
        esc === "x" &&
        isHexDigit(source[i + 2]) &&
        isHexDigit(source[i + 3])
      ) {
        atomMin = 1;
        i += 4;
      } else if (esc === "u" && isHex4(source, i + 2)) {
        atomMin = 1;
        i += 6;
      } else if (esc === "c" && isAsciiLetter(source[i + 2])) {
        atomMin = 1;
        i += 3;
      } else {
        atomMin = 1;
        i += 2;
      }
    } else if (ch === "[") {
      i = skipCharClass(source, i);
      atomMin = 1;
    } else if (ch === "^" || ch === "$") {
      atomMin = 0;
      i++;
    } else if (ch === "(") {
      if (source[i + 1] === "?") {
        const kind = source[i + 2];
        if (
          kind === "=" ||
          kind === "!" ||
          (kind === "<" && (source[i + 3] === "=" || source[i + 3] === "!"))
        ) {
          const close = findMatchingParen(source, i);
          if (close === -1) {
            return null;
          }
          atomMin = 0;
          i = close + 1;
        } else if (kind === ":") {
          const sub = minConsumedSequence(source, i + 3, true);
          if (!sub) {
            return null;
          }
          atomMin = sub.minLen;
          i = sub.endIdx;
        } else if (kind === "<") {
          const close = source.indexOf(">", i + 3);
          if (close === -1) {
            return null;
          }
          const sub = minConsumedSequence(source, close + 1, true);
          if (!sub) {
            return null;
          }
          atomMin = sub.minLen;
          i = sub.endIdx;
        } else {
          return null;
        }
      } else {
        const sub = minConsumedSequence(source, i + 1, true);
        if (!sub) {
          return null;
        }
        atomMin = sub.minLen;
        i = sub.endIdx;
      }
    } else if (ch === "*" || ch === "+" || ch === "?") {
      return null;
    } else {
      atomMin = 1;
      i++;
    }

    const q = source[i];
    if (q === "*" || q === "?") {
      atomMin = 0;
      i++;
      if (source[i] === "?") {
        i++;
      }
    } else if (q === "+") {
      i++;
      if (source[i] === "?") {
        i++;
      }
    } else if (q === "{") {
      let j = i + 1;
      let minDigits = "";
      while (j < source.length && source[j] >= "0" && source[j] <= "9") {
        minDigits += source[j++];
      }
      if (minDigits.length > 0 && (source[j] === "}" || source[j] === ",")) {
        if (source[j] === "}") {
          j++;
        } else {
          j++;
          while (j < source.length && source[j] >= "0" && source[j] <= "9") {
            j++;
          }
          if (source[j] !== "}") {
            return null;
          }
          j++;
        }
        if (source[j] === "?") {
          j++;
        }
        atomMin *= Number(minDigits);
        i = j;
      }
    }

    branchMin += atomMin;
  }

  if (stopAtParen && (i >= source.length || source[i] !== ")")) {
    return null;
  }

  if (branchMin < minAcrossBranches) {
    minAcrossBranches = branchMin;
  }

  return { endIdx: stopAtParen ? i + 1 : i, minLen: minAcrossBranches };
}

function getMinConsumedLen(source) {
  const res = minConsumedSequence(source, 0, false);
  return res ? res.minLen : 0;
}

function skipQuantifier(source, startIdx) {
  let i = startIdx;
  const q = source[i];
  if (q === "*" || q === "+" || q === "?") {
    i++;
    if (source[i] === "?") {
      i++;
    }
    return i;
  }
  if (q === "{") {
    let j = i + 1;
    let minDigits = 0;
    while (j < source.length && source[j] >= "0" && source[j] <= "9") {
      minDigits++;
      j++;
    }
    if (minDigits > 0 && (source[j] === "}" || source[j] === ",")) {
      if (source[j] === "}") {
        j++;
      } else {
        j++;
        while (j < source.length && source[j] >= "0" && source[j] <= "9") {
          j++;
        }
        if (source[j] !== "}") {
          return startIdx;
        }
        j++;
      }
      if (source[j] === "?") {
        j++;
      }
      return j;
    }
  }
  return startIdx;
}

function hasTopLevelAlternation(source) {
  let depth = 0;
  for (let i = 0; i < source.length; i++) {
    const ch = source[i];
    if (ch === "\\") {
      i++;
    } else if (ch === "[") {
      i = skipCharClass(source, i) - 1;
    } else if (ch === "(") {
      depth++;
    } else if (ch === ")") {
      depth--;
    } else if (ch === "|" && depth === 0) {
      return true;
    }
  }
  return false;
}

function extractTrailingAssertion(part, baseFlags) {
  let s = part;
  while (
    s.length >= 2 &&
    s[0] === "(" &&
    findMatchingParen(s, 0) === s.length - 1
  ) {
    let innerStart = -1;
    if (s[1] !== "?") {
      innerStart = 1;
    } else if (s[2] === ":") {
      innerStart = 3;
    } else if (s[2] === "<" && s[3] !== "=" && s[3] !== "!") {
      const close = s.indexOf(">", 3);
      if (close !== -1) {
        innerStart = close + 1;
      }
    }
    if (innerStart === -1) {
      break;
    }
    const inner = s.slice(innerStart, -1);
    if (hasTopLevelAlternation(inner)) {
      break;
    }
    s = inner;
  }

  let trailingStart = -1;
  let i = 0;
  while (i < s.length) {
    const atomStart = i;
    const ch = s[i];
    let isAssertion = false;
    let atomEnd;

    if (ch === "\\") {
      const next = s[i + 1];
      if (!next) {
        return null;
      }
      if (next === "b" || next === "B") {
        isAssertion = true;
        atomEnd = i + 2;
      } else if (next === "x" && isHexDigit(s[i + 2]) && isHexDigit(s[i + 3])) {
        atomEnd = i + 4;
      } else if (next === "u" && isHex4(s, i + 2)) {
        atomEnd = i + 6;
      } else if (next === "c" && isAsciiLetter(s[i + 2])) {
        atomEnd = i + 3;
      } else {
        atomEnd = i + 2;
      }
    } else if (ch === "[") {
      atomEnd = skipCharClass(s, i);
    } else if (ch === "(") {
      const close = findMatchingParen(s, i);
      if (close === -1) {
        return null;
      }
      if (
        s[i + 1] === "?" &&
        (s[i + 2] === "=" ||
          s[i + 2] === "!" ||
          (s[i + 2] === "<" && (s[i + 3] === "=" || s[i + 3] === "!")))
      ) {
        isAssertion = true;
      }
      atomEnd = close + 1;
    } else if (ch === "^" || ch === "$") {
      isAssertion = true;
      atomEnd = i + 1;
    } else if (ch === "|") {
      return null;
    } else {
      atomEnd = i + 1;
    }

    const quantEnd = skipQuantifier(s, atomEnd);
    if (quantEnd > atomEnd) {
      isAssertion = false;
      atomEnd = quantEnd;
    }

    if (isAssertion) {
      if (trailingStart === -1) {
        trailingStart = atomStart;
      }
    } else {
      trailingStart = -1;
    }
    i = atomEnd;
  }

  if (trailingStart === -1) {
    return null;
  }

  const tail = s.slice(trailingStart);
  if (analyzeRightContext(tail).maxLookaheadLen !== Infinity) {
    return null;
  }

  const relaxedFlags = baseFlags.replace("d", "");
  try {
    return new RegExp(tail, `${relaxedFlags}g`);
  } catch {
    return null;
  }
}

function buildRelaxedBody(source, baseFlags) {
  let out = "";
  let i = 0;
  while (i < source.length) {
    const ch = source[i];
    if (ch === "\\") {
      const next = source[i + 1];
      if (!next) {
        return null;
      }
      if (next === "b" || next === "B") {
        out += "(?:)";
        i += 2;
      } else if (next === "k" && source[i + 2] === "<") {
        const close = source.indexOf(">", i + 3);
        if (close === -1) {
          return null;
        }
        out += source.slice(i, close + 1);
        i = close + 1;
      } else {
        out += source.slice(i, i + 2);
        i += 2;
      }
    } else if (ch === "[") {
      const end = skipCharClass(source, i);
      out += source.slice(i, end);
      i = end;
    } else if (ch === "$") {
      out += "(?:)";
      i++;
    } else if (ch === "(" && source[i + 1] === "?") {
      const kind = source[i + 2];
      if (kind === "=" || kind === "!") {
        const close = findMatchingParen(source, i);
        if (close === -1) {
          return null;
        }
        out += "(?:)";
        i = close + 1;
      } else if (kind === "<") {
        if (source[i + 3] === "=" || source[i + 3] === "!") {
          const close = findMatchingParen(source, i);
          if (close === -1) {
            return null;
          }
          const lookbehind = source.slice(i, close + 1);
          if (analyzeRightContext(lookbehind).hasRightContext) {
            return null;
          }
          out += lookbehind;
          i = close + 1;
        } else {
          const close = source.indexOf(">", i + 3);
          if (close === -1) {
            return null;
          }
          out += source.slice(i, close + 1);
          i = close + 1;
        }
      } else {
        out += "(";
        i++;
      }
    } else {
      out += ch;
      i++;
    }
  }

  const relaxedFlags = baseFlags.replace("d", "");
  try {
    return new RegExp(out, `${relaxedFlags}y`);
  } catch {
    return null;
  }
}

function analyzeRightContext(source) {
  let hasRightContext = false;
  let maxLookaheadLen = 0;
  let maxLookbehindLen = 0;

  let i = 0;
  while (i < source.length) {
    const ch = source[i];
    if (ch === "\\") {
      const next = source[i + 1];
      if (next === "b" || next === "B") {
        hasRightContext = true;
        if (maxLookaheadLen < 1) {
          maxLookaheadLen = 1;
        }
      } else if (next === "k" && source[i + 2] === "<") {
        const close = source.indexOf(">", i + 3);
        if (close !== -1) {
          i = close + 1;
          continue;
        }
      }
      i += 2;
      continue;
    }

    if (ch === "[") {
      i = skipCharClass(source, i);
      continue;
    }

    if (ch === "$") {
      hasRightContext = true;
      if (maxLookaheadLen < 1) {
        maxLookaheadLen = 1;
      }
      i++;
      continue;
    }

    if (ch === "(" && source[i + 1] === "?") {
      const kind = source[i + 2];
      if (kind === "<") {
        if (source[i + 3] === "=" || source[i + 3] === "!") {
          if (maxLookbehindLen < Infinity) {
            const measured = measureAssertionSequence(
              source,
              i + 4,
              "behind",
              true
            );
            if (!measured) {
              maxLookbehindLen = Infinity;
            } else if (measured.maxReach > maxLookbehindLen) {
              maxLookbehindLen = measured.maxReach;
            }
          }
          i += 4;
          continue;
        }
        const close = source.indexOf(">", i + 3);
        if (close !== -1) {
          i = close + 1;
          continue;
        }
      } else if (kind === "=" || kind === "!") {
        hasRightContext = true;
        if (maxLookaheadLen < Infinity) {
          const measured = measureAssertionSequence(
            source,
            i + 3,
            "ahead",
            true
          );
          if (!measured) {
            maxLookaheadLen = Infinity;
            i += 3;
            continue;
          }
          if (measured.maxReach > maxLookaheadLen) {
            maxLookaheadLen = measured.maxReach;
          }
          i = measured.endIdx;
          continue;
        }
        i += 3;
        continue;
      }
    }

    i++;
  }

  const minConsumedLen = getMinConsumedLen(source);
  return {
    hasRightContext,
    maxLookaheadLen,
    maxLookbehindLen,
    minConsumedLen,
    canMatchEmpty: minConsumedLen === 0,
  };
}

function splitTopLevelAlternation(source, flags) {
  if (source.length < 3 || source[0] !== "(" || source[1] === "?") {
    return null;
  }

  if (findMatchingParen(source, 0) !== source.length - 1) {
    return null;
  }

  let inner = source.slice(1, -1);
  while (
    inner.length >= 4 &&
    inner[0] === "(" &&
    inner[1] === "?" &&
    inner[2] === ":" &&
    findMatchingParen(inner, 0) === inner.length - 1
  ) {
    inner = inner.slice(3, -1);
  }

  const parts = [];
  let partStart = 0;
  let depth = 0;
  for (let i = 0; i < inner.length; i++) {
    const ch = inner[i];
    if (ch === "\\") {
      const next = inner[i + 1];
      if (
        (next >= "1" && next <= "9") ||
        (next === "k" && inner[i + 2] === "<")
      ) {
        return null;
      }
      i++;
    } else if (ch === "[") {
      i = skipCharClass(inner, i) - 1;
    } else if (ch === "(") {
      depth++;
    } else if (ch === ")") {
      depth--;
    } else if (ch === "|" && depth === 0) {
      parts.push(inner.slice(partStart, i));
      partStart = i + 1;
    }
  }

  if (parts.length === 0) {
    return null;
  }
  parts.push(inner.slice(partStart));

  const baseFlags = flags.replace("g", "").replace("y", "");
  const branches = [];
  let pendingFiniteParts = [];

  const flushFinite = () => {
    if (pendingFiniteParts.length === 0) {
      return;
    }
    const merged = `(${pendingFiniteParts.join("|")})`;
    branches.push({
      global: new RegExp(merged, `${baseFlags}g`),
      sticky: new RegExp(merged, `${baseFlags}y`),
      context: analyzeRightContext(merged),
    });
    pendingFiniteParts = [];
  };

  for (const part of parts) {
    const wrapped = `(${part})`;
    const context = analyzeRightContext(wrapped);
    if (context.maxLookaheadLen < Infinity) {
      pendingFiniteParts.push(part);
    } else {
      flushFinite();
      branches.push({
        global: new RegExp(wrapped, `${baseFlags}g`),
        sticky: new RegExp(wrapped, `${baseFlags}y`),
        relaxedSticky: buildRelaxedBody(wrapped, baseFlags),
        tailGlobal: extractTrailingAssertion(part, baseFlags),
        context,
      });
    }
  }
  flushFinite();

  return branches;
}

function getBoundedRegex(regex, rem, sticky, cache) {
  let bounded = cache.get(rem);
  if (!bounded) {
    const baseFlags = regex.flags.replace("g", "").replace("y", "");
    bounded = new RegExp(
      `(?:${regex.source})(?=[\\s\\S]{${rem}})`,
      `${baseFlags}${sticky ? "y" : "g"}`
    );
    cache.set(rem, bounded);
  }
  return bounded;
}

function getPrefixBoundedStickyRegex(regex, limit, cache) {
  const key = -1 - limit;
  let bounded = cache.get(key);
  if (!bounded) {
    const baseFlags = regex.flags.replace("g", "").replace("y", "");
    bounded = new RegExp(
      `(?:${regex.source})(?<=^[\\s\\S]{0,${limit}})`,
      `${baseFlags}y`
    );
    cache.set(key, bounded);
  }
  return bounded;
}

function matchBoundedStickyAtStart(
  regex,
  rightContext,
  str,
  fullStart,
  gapEnd,
  cache
) {
  if (rightContext.maxLookaheadLen < Infinity) {
    const checkEnd = Math.min(
      str.length,
      gapEnd + rightContext.maxLookaheadLen
    );
    const checkStr = checkEnd < str.length ? str.slice(0, checkEnd) : str;
    const rem = checkStr.length - gapEnd;
    const bounded = getBoundedRegex(regex, rem, true, cache);
    bounded.lastIndex = fullStart;
    return bounded.exec(checkStr);
  }

  if (rightContext.maxLookbehindLen < Infinity && !regex.multiline) {
    const leftPad = Math.max(1, rightContext.maxLookbehindLen);
    const sliceStart = fullStart > leftPad ? fullStart - leftPad : 0;
    const offset = fullStart - sliceStart;
    const limit = offset + (gapEnd - fullStart);
    const subStr = sliceStart > 0 ? str.slice(sliceStart) : str;
    const bounded = getPrefixBoundedStickyRegex(regex, limit, cache);
    bounded.lastIndex = offset;
    const match = bounded.exec(subStr);
    if (match && sliceStart > 0) {
      match.index += sliceStart;
      if (match.indices) {
        for (let k = 0; k < match.indices.length; k++) {
          if (match.indices[k]) {
            match.indices[k] = [
              match.indices[k][0] + sliceStart,
              match.indices[k][1] + sliceStart,
            ];
          }
        }
      }
    }
    return match;
  }

  const rem = str.length - gapEnd;
  if (!regex.multiline && gapEnd <= rem) {
    const bounded = getPrefixBoundedStickyRegex(regex, gapEnd, cache);
    bounded.lastIndex = fullStart;
    return bounded.exec(str);
  }
  const bounded = getBoundedRegex(regex, rem, true, cache);
  bounded.lastIndex = fullStart;
  return bounded.exec(str);
}

function scanUncensoredGap(regex, str, gapStart, gapEnd, out, censoredRanges) {
  const gapSlice = str.slice(0, gapEnd);
  regex.lastIndex = gapStart;
  let match = regex.exec(gapSlice);
  while (match) {
    pushCapturedMatch(match, out, censoredRanges);
    if (match[0].length === 0) {
      regex.lastIndex =
        match.index + (gapSlice.codePointAt(match.index) > 0xffff ? 2 : 1);
      if (regex.lastIndex > gapEnd) {
        break;
      }
    }
    match = regex.exec(gapSlice);
  }
}

function scanFiniteContextGap(
  regex,
  str,
  gapStart,
  gapEnd,
  maxLookaheadLen,
  boundedGlobalCache,
  out,
  censoredRanges
) {
  const checkEnd = Math.min(str.length, gapEnd + maxLookaheadLen);
  const checkStr = checkEnd < str.length ? str.slice(0, checkEnd) : str;
  const rem = checkStr.length - gapEnd;
  const boundedGlobal = getBoundedRegex(regex, rem, false, boundedGlobalCache);
  boundedGlobal.lastIndex = gapStart;
  let match = boundedGlobal.exec(checkStr);
  while (match) {
    pushCapturedMatch(match, out, censoredRanges);
    if (match[0].length === 0) {
      boundedGlobal.lastIndex = match.index + 1;
      if (boundedGlobal.lastIndex > gapEnd) {
        break;
      }
    }
    match = boundedGlobal.exec(checkStr);
  }
}

function hasTailMatchInRange(tailGlobal, state, str, minEnd, gapEnd) {
  if (minEnd > gapEnd) {
    return false;
  }
  if (state.tailExhausted) {
    return false;
  }
  if (state.tailMatch && state.tailMatch.index >= minEnd) {
    return state.tailMatch.index <= gapEnd;
  }
  tailGlobal.lastIndex = minEnd;
  const match = tailGlobal.exec(str);
  state.tailMatch = match;
  if (!match) {
    state.tailExhausted = true;
    return false;
  }
  return match.index <= gapEnd;
}

function nextBranchGapMatch(
  branch,
  state,
  str,
  pos,
  gapEnd,
  gapSlice,
  branchGlobalCaches,
  branchStickyCaches
) {
  const ctx = branch.context;
  if (!ctx.hasRightContext) {
    branch.global.lastIndex = pos;
    return branch.global.exec(gapSlice);
  }

  if (ctx.maxLookaheadLen < Infinity) {
    const checkEnd = Math.min(str.length, gapEnd + ctx.maxLookaheadLen);
    const checkStr = checkEnd < str.length ? str.slice(0, checkEnd) : str;
    const rem = checkStr.length - gapEnd;
    let cache = branchGlobalCaches.get(branch);
    if (!cache) {
      cache = new Map();
      branchGlobalCaches.set(branch, cache);
    }
    const bounded = getBoundedRegex(branch.global, rem, false, cache);
    bounded.lastIndex = pos;
    return bounded.exec(checkStr);
  }

  if (state.exhausted) {
    return null;
  }

  let searchPos = pos;
  if (state.match && state.match.index >= searchPos) {
    if (state.match.index > gapEnd) {
      return null;
    }
    if (state.match.index + state.match[0].length <= gapEnd) {
      return state.match;
    }
  }

  while (searchPos <= gapEnd) {
    if (
      branch.tailGlobal &&
      !hasTailMatchInRange(
        branch.tailGlobal,
        state,
        str,
        searchPos + ctx.minConsumedLen,
        gapEnd
      )
    ) {
      return null;
    }

    let m;
    if (state.match && state.match.index >= searchPos) {
      m = state.match;
    } else {
      branch.global.lastIndex = searchPos;
      m = branch.global.exec(str);
      state.match = m;
      if (!m) {
        state.exhausted = true;
        return null;
      }
    }

    if (m.index > gapEnd) {
      return null;
    }

    if (m.index + m[0].length <= gapEnd) {
      return m;
    }

    let stickyCache = branchStickyCaches.get(branch);
    if (!stickyCache) {
      stickyCache = new Map();
      branchStickyCaches.set(branch, stickyCache);
    }
    const shorter = matchBoundedStickyAtStart(
      branch.sticky,
      ctx,
      str,
      m.index,
      gapEnd,
      stickyCache
    );
    if (shorter) {
      return shorter;
    }
    searchPos = m.index + 1;
  }

  return null;
}

function matchBranchStickyAt(
  branch,
  state,
  str,
  p,
  gapEnd,
  gapSlice,
  branchStickyCaches
) {
  const ctx = branch.context;
  if (!ctx.hasRightContext) {
    branch.sticky.lastIndex = p;
    return branch.sticky.exec(gapSlice);
  }

  if (ctx.maxLookaheadLen === Infinity) {
    if (state.exhausted) {
      return null;
    }
    if (state.match && state.match.index > p) {
      return null;
    }
    if (
      state.match &&
      state.match.index === p &&
      state.match.index + state.match[0].length <= gapEnd
    ) {
      return state.match;
    }

    if (
      branch.tailGlobal &&
      !hasTailMatchInRange(
        branch.tailGlobal,
        state,
        str,
        p + ctx.minConsumedLen,
        gapEnd
      )
    ) {
      return null;
    }

    if (branch.relaxedSticky) {
      branch.relaxedSticky.lastIndex = p;
      if (!branch.relaxedSticky.exec(gapSlice)) {
        return null;
      }
    }

    branch.sticky.lastIndex = p;
    const full = branch.sticky.exec(str);
    if (!full) {
      return null;
    }
    if (full.index + full[0].length <= gapEnd) {
      return full;
    }
  }

  let stickyCache = branchStickyCaches.get(branch);
  if (!stickyCache) {
    stickyCache = new Map();
    branchStickyCaches.set(branch, stickyCache);
  }
  return matchBoundedStickyAtStart(
    branch.sticky,
    ctx,
    str,
    p,
    gapEnd,
    stickyCache
  );
}

function scanSplitBranchesGap(
  branches,
  branchStates,
  str,
  gapStart,
  gapEnd,
  branchGlobalCaches,
  branchStickyCaches,
  out,
  censoredRanges
) {
  const gapSlice = str.slice(0, gapEnd);
  const count = branches.length;
  const current = new Array(count).fill(undefined);
  let pos = gapStart;

  while (pos <= gapEnd) {
    let bestIdx = -1;
    let bestStart = Infinity;
    let bestMatch = null;

    for (let b = 0; b < count; b++) {
      if (bestStart === pos) {
        break;
      }

      let m = current[b];
      if (m === undefined) {
        const maxStart = gapEnd - branches[b].context.minConsumedLen;
        if (maxStart < pos) {
          current[b] = null;
          continue;
        }
        if (
          branches[b].tailGlobal &&
          !hasTailMatchInRange(
            branches[b].tailGlobal,
            branchStates[b],
            str,
            pos + branches[b].context.minConsumedLen,
            gapEnd
          )
        ) {
          current[b] = null;
          continue;
        }
        const prefixEnd =
          bestStart < Infinity
            ? Math.min(bestStart, maxStart + 1)
            : maxStart + 1;
        if (
          (bestStart < Infinity ||
            branches[b].context.maxLookaheadLen === Infinity) &&
          prefixEnd - pos <= STICKY_PREFIX_LIMIT
        ) {
          m = null;
          for (let p = pos; p < prefixEnd; p++) {
            const found = matchBranchStickyAt(
              branches[b],
              branchStates[b],
              str,
              p,
              gapEnd,
              gapSlice,
              branchStickyCaches
            );
            if (found) {
              m = found;
              break;
            }
          }
          if (m || bestStart === Infinity) {
            current[b] = m;
          }
        } else {
          m = nextBranchGapMatch(
            branches[b],
            branchStates[b],
            str,
            pos,
            gapEnd,
            gapSlice,
            branchGlobalCaches,
            branchStickyCaches
          );
          current[b] = m;
        }
      }

      if (m && m.index < bestStart) {
        bestStart = m.index;
        bestIdx = b;
        bestMatch = m;
      }
    }

    if (bestIdx === -1) {
      break;
    }

    pushCapturedMatch(bestMatch, out, censoredRanges);
    pos = bestMatch.index + Math.max(bestMatch[0].length, 1);

    if (pos > gapEnd) {
      break;
    }

    for (let b = 0; b < count; b++) {
      const m = current[b];
      if (m && m.index < pos) {
        current[b] = undefined;
      }
    }
  }
}

function findReplacerMatches(
  regex,
  str,
  unicode,
  rightContext,
  censoredRanges
) {
  const out = [];
  regex.lastIndex = 0;
  let cIdx = 0;
  let boundedCache = null;
  let branchGlobalCaches = null;
  let branchStickyCaches = null;
  let branchStates = null;
  let match = regex.exec(str);
  while (match) {
    const captured = match[1];
    if (captured !== undefined) {
      const fullStart = match.index;
      const fullEnd = fullStart + match[0].length;

      if (censoredRanges) {
        while (
          cIdx < censoredRanges.length &&
          censoredRanges[cIdx].end <= fullStart
        ) {
          cIdx++;
        }
        if (
          cIdx < censoredRanges.length &&
          censoredRanges[cIdx].start < fullEnd
        ) {
          if (
            unicode ||
            rightContext.maxLookaheadLen < Infinity ||
            rightContext.branches
          ) {
            let lastOverlap = cIdx;
            while (
              lastOverlap + 1 < censoredRanges.length &&
              censoredRanges[lastOverlap + 1].start < fullEnd
            ) {
              lastOverlap++;
            }

            let searchPos = fullStart;
            const useSplitBranches =
              !unicode &&
              rightContext.maxLookaheadLen === Infinity &&
              rightContext.branches;
            const finiteRightContext =
              !unicode &&
              rightContext.hasRightContext &&
              rightContext.maxLookaheadLen < Infinity;

            if (finiteRightContext) {
              boundedCache ??= new Map();
            } else if (useSplitBranches) {
              branchGlobalCaches ??= new Map();
              branchStickyCaches ??= new Map();
              branchStates ??= rightContext.branches.map(() => ({
                match: null,
                exhausted: false,
                tailMatch: null,
                tailExhausted: false,
              }));
            }

            for (let r = cIdx; r <= lastOverlap; r++) {
              const gapEnd = censoredRanges[r].start;
              if (
                searchPos < gapEnd ||
                (searchPos === gapEnd && rightContext.canMatchEmpty)
              ) {
                if (useSplitBranches) {
                  scanSplitBranchesGap(
                    rightContext.branches,
                    branchStates,
                    str,
                    searchPos,
                    gapEnd,
                    branchGlobalCaches,
                    branchStickyCaches,
                    out,
                    censoredRanges
                  );
                } else if (finiteRightContext) {
                  scanFiniteContextGap(
                    regex,
                    str,
                    searchPos,
                    gapEnd,
                    rightContext.maxLookaheadLen,
                    boundedCache,
                    out,
                    censoredRanges
                  );
                } else {
                  scanUncensoredGap(
                    regex,
                    str,
                    searchPos,
                    gapEnd,
                    out,
                    censoredRanges
                  );
                }
              }
              searchPos = censoredRanges[r].end;
            }
            const minNext =
              fullStart +
              (unicode && str.codePointAt(fullStart) > 0xffff ? 2 : 1);
            regex.lastIndex = Math.max(searchPos, minNext);
            cIdx = lastOverlap + 1;
            if (regex.lastIndex > str.length) {
              break;
            }
          } else if (
            fullStart < censoredRanges[cIdx].start ||
            (fullStart === censoredRanges[cIdx].start &&
              rightContext.canMatchEmpty)
          ) {
            const gapEnd = censoredRanges[cIdx].start;
            boundedCache ??= new Map();
            const shorter = matchBoundedStickyAtStart(
              regex,
              rightContext,
              str,
              fullStart,
              gapEnd,
              boundedCache
            );
            if (shorter) {
              pushCapturedMatch(shorter, out, censoredRanges);
            }
            if (fullStart === gapEnd) {
              const minNext =
                fullStart +
                (unicode && str.codePointAt(fullStart) > 0xffff ? 2 : 1);
              regex.lastIndex = Math.max(censoredRanges[cIdx].end, minNext);
              cIdx++;
              if (regex.lastIndex > str.length) {
                break;
              }
            } else if (shorter) {
              regex.lastIndex = fullStart + Math.max(shorter[0].length, 1);
            } else {
              regex.lastIndex = fullStart + 1;
            }
          } else {
            const minNext =
              fullStart +
              (unicode && str.codePointAt(fullStart) > 0xffff ? 2 : 1);
            regex.lastIndex = Math.max(censoredRanges[cIdx].end, minNext);
            cIdx++;
            if (regex.lastIndex > str.length) {
              break;
            }
          }

          match = regex.exec(str);
          continue;
        }
      }

      pushCapturedMatch(match, out, censoredRanges);
    }
    if (match[0].length === 0) {
      regex.lastIndex =
        match.index +
        (unicode && str.codePointAt(match.index) > 0xffff ? 2 : 1);
    }
    match = regex.exec(str);
  }
  return out;
}

function applyEmoji(
  content,
  state,
  emojiUnicodeReplacer,
  enableShortcuts,
  inlineEmoji,
  customEmojiTranslation,
  watchedWordReplacers,
  censor,
  emojiDenyList
) {
  let result = null;
  let start = 0;

  if (emojiUnicodeReplacer) {
    content = emojiUnicodeReplacer(content);
  }

  let censoredRanges = null;

  if (content && watchedWordReplacers) {
    censoredRanges = findCensoredRangesWithDenyList(
      content,
      censor,
      state,
      enableShortcuts,
      inlineEmoji,
      customEmojiTranslation,
      emojiDenyList
    );

    let anyReplaced = false;

    for (const {
      regex,
      replacement,
      unicode,
      rightContext,
    } of watchedWordReplacers) {
      const matches = findReplacerMatches(
        regex,
        content,
        unicode,
        rightContext,
        censoredRanges
      );
      if (matches.length === 0) {
        continue;
      }

      const parts = [];
      const nextCensoredRanges = censoredRanges ? [] : null;
      let lastPos = 0;
      let cIdx = 0;
      let delta = 0;
      for (const { start: matchIndex, end: matchEnd } of matches) {
        if (matchIndex < lastPos) {
          continue;
        }

        if (censoredRanges) {
          while (
            cIdx < censoredRanges.length &&
            censoredRanges[cIdx].end <= matchIndex
          ) {
            nextCensoredRanges.push({
              start: censoredRanges[cIdx].start + delta,
              end: censoredRanges[cIdx].end + delta,
            });
            cIdx++;
          }
        }

        parts.push(content.slice(lastPos, matchIndex), replacement);
        lastPos = matchEnd;
        delta += replacement.length - (matchEnd - matchIndex);
      }

      if (censoredRanges) {
        while (cIdx < censoredRanges.length) {
          nextCensoredRanges.push({
            start: censoredRanges[cIdx].start + delta,
            end: censoredRanges[cIdx].end + delta,
          });
          cIdx++;
        }
        censoredRanges = nextCensoredRanges;
      }

      if (lastPos > 0 || parts.length > 0) {
        parts.push(content.slice(lastPos));
        content = parts.join("");
        anyReplaced = true;
      }
    }

    if (!anyReplaced) {
      censoredRanges = null;
    }
  }

  // prevent denied emoji and aliases from being rendered
  if (content && emojiDenyList?.length > 0) {
    const stripped = stripDeniedEmojis(content, emojiDenyList, {
      censoredRanges,
    });
    content = stripped.content;
    censoredRanges = stripped.censoredRanges;
  }

  let end = content.length;
  let cRangeIdx = 0;

  const createTextToken = (segStart, segEnd) => {
    const text = new state.Token("text", "", 0);
    text.content = content.slice(segStart, segEnd);

    if (censoredRanges) {
      while (
        cRangeIdx < censoredRanges.length &&
        censoredRanges[cRangeIdx].end <= segStart
      ) {
        cRangeIdx++;
      }

      let tokenRanges = null;
      let k = cRangeIdx;
      while (k < censoredRanges.length && censoredRanges[k].start < segEnd) {
        const rangeStart =
          Math.max(censoredRanges[k].start, segStart) - segStart;
        const rangeEnd = Math.min(censoredRanges[k].end, segEnd) - segStart;
        if (rangeStart < rangeEnd) {
          tokenRanges = tokenRanges || [];
          tokenRanges.push({ start: rangeStart, end: rangeEnd });
        }
        if (censoredRanges[k].end <= segEnd) {
          cRangeIdx = k + 1;
        }
        k++;
      }

      if (tokenRanges) {
        text._censoredRanges = tokenRanges;
      }
    }

    return text;
  };

  for (let i = 0; i < content.length - 1; i++) {
    const match = matchEmojiAt(
      content,
      i,
      state,
      enableShortcuts,
      inlineEmoji,
      customEmojiTranslation
    );

    if (match) {
      result = result || [];

      if (i - start > 0) {
        result.push(createTextToken(start, i));
      }

      result.push(buildEmojiToken(match.info, state));

      end = start = i + match.offset;
      i += match.offset - 1;
    }
  }

  if (end < content.length) {
    result.push(createTextToken(end, content.length));
  }

  // we check for a result <= 5 because we support maximum 3 large emojis
  // EMOJI SPACE EMOJI SPACE EMOJI => 5 tokens
  if (result && result.length > 0 && result.length <= 5) {
    // we ensure line starts and ends with an emoji
    // and has no more than 3 emojis
    if (
      result[0].type === "emoji" &&
      result[result.length - 1].type === "emoji" &&
      result.filter((r) => r.type === "emoji").length <= 3
    ) {
      let onlyEmojiLine = true;
      let index = 0;

      const checkNextToken = (t) => {
        if (!t) {
          return;
        }

        if (!["emoji", "text"].includes(t.type)) {
          onlyEmojiLine = false;
        }

        // a text token should always have an emoji before
        // and be a space
        if (
          t.type === "text" &&
          ((result[index - 1] && result[index - 1].type !== "emoji") ||
            t.content !== " ")
        ) {
          onlyEmojiLine = false;
        }

        // exit as soon as possible
        if (onlyEmojiLine) {
          index += 1;
          checkNextToken(result[index]);
        }
      };

      checkNextToken(result[index]);

      if (onlyEmojiLine) {
        result.forEach((r) => {
          if (r.type === "emoji") {
            applyOnlyEmojiClass(r);
          }
        });
      }
    }
  }

  return result;
}

function applyOnlyEmojiClass(token) {
  token.attrs.forEach((attr) => {
    if (attr[0] === "class") {
      attr[1] = `${attr[1]} only-emoji`;
    }
  });
}

export function setup(helper) {
  helper.registerOptions((opts, siteSettings, state) => {
    opts.features.emoji = !state.disableEmojis && !!siteSettings.enable_emoji;
    opts.features.emojiShortcuts = !!siteSettings.enable_emoji_shortcuts;
    opts.features.inlineEmoji = !!siteSettings.enable_inline_emoji_translation;
    opts.emojiSet = siteSettings.emoji_set || "";
    opts.customEmoji = state.customEmoji;
    opts.emojiCDNUrl = siteSettings.external_emoji_url;
    opts.emojiDenyList = state.emojiDenyList;
    opts.watchedWordsRegularExpressions =
      !!siteSettings.watched_words_regular_expressions;
  });

  helper.registerPlugin((md) => {
    const unicode = !md.options.discourse.watchedWordsRegularExpressions;
    const flags = unicode ? "gud" : "gd";
    const replacers = md.options.discourse.watchedWordsReplace
      ? Object.entries(md.options.discourse.watchedWordsReplace).map(
          ([regexpString, options]) => {
            const rightContext = unicode
              ? {
                  hasRightContext: false,
                  maxLookaheadLen: 0,
                  maxLookbehindLen: 0,
                  minConsumedLen: 0,
                  canMatchEmpty: true,
                }
              : analyzeRightContext(regexpString);
            if (!unicode && rightContext.maxLookaheadLen === Infinity) {
              rightContext.branches = splitTopLevelAlternation(
                regexpString,
                flags
              );
            }
            return {
              regex: new RegExp(regexpString, flags),
              replacement: options.replacement ?? "",
              unicode,
              rightContext,
            };
          }
        )
      : [];
    const watchedWordReplacers = replacers.length > 0 ? replacers : null;
    const censoredRegexps = md.options.discourse.censoredRegexp;
    const censor =
      md.options.discourse.features.censored &&
      watchedWordReplacers &&
      Array.isArray(censoredRegexps) &&
      censoredRegexps.length > 0
        ? censorRangesFn(censoredRegexps)
        : null;

    md.core.ruler.push("emoji", (state) =>
      md.options.discourse.helpers.textReplace(state, (c, s) =>
        applyEmoji(
          c,
          s,
          md.options.discourse.emojiUnicodeReplacer,
          md.options.discourse.features.emojiShortcuts,
          md.options.discourse.features.inlineEmoji,
          md.options.discourse.customEmojiTranslation,
          watchedWordReplacers,
          censor,
          md.options.discourse.emojiDenyList
        )
      )
    );
  });

  helper.allowList([
    "img[class=emoji]",
    "img[class=emoji emoji-custom]",
    "img[class=emoji emoji-custom only-emoji]",
    "img[class=emoji only-emoji]",
    "img[loading=lazy]",
    "img[width=20]",
    "img[height=20]",
  ]);
}
