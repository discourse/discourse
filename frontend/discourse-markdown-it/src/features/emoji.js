import { censorFn } from "pretty-text/censored-words";
import { buildEmojiUrl, isCustomEmoji } from "pretty-text/emoji";
import { translations } from "pretty-text/emoji/data";
import { CENSOR_CHAR } from "./censored.js";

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
    const censored = censor(segment);
    if (censored === segment) {
      return;
    }

    let rangeStart = -1;
    for (let j = 0; j < segment.length; j++) {
      if (censored[j] !== segment[j]) {
        if (rangeStart === -1) {
          rangeStart = j;
        }
      } else if (rangeStart !== -1) {
        ranges.push({ start: segStart + rangeStart, end: segStart + j });
        rangeStart = -1;
      }
    }
    if (rangeStart !== -1) {
      ranges.push({
        start: segStart + rangeStart,
        end: segStart + segment.length,
      });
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

function findReplacerMatches(regex, str, unicode) {
  const out = [];
  regex.lastIndex = 0;
  let match = regex.exec(str);
  while (match) {
    const captured = match[1];
    if (captured !== undefined) {
      const matchIndex = match.index + match[0].indexOf(captured);
      out.push({
        fullStart: match.index,
        fullEnd: match.index + match[0].length,
        start: matchIndex,
        end: matchIndex + captured.length,
      });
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

function advanceMatchCursor(list, cursor, targetStart, targetEnd) {
  while (cursor < list.length) {
    const item = list[cursor];
    if (
      item.start < targetStart ||
      (item.start === targetStart && item.end < targetEnd)
    ) {
      cursor++;
    } else {
      break;
    }
  }
  return cursor;
}

function hasExactMatchAt(list, cursor, targetStart, targetEnd) {
  return (
    cursor < list.length &&
    list[cursor].start === targetStart &&
    list[cursor].end === targetEnd
  );
}

function isAsciiWordChar(ch) {
  const code = ch.charCodeAt(0);
  return (
    (code >= 0x30 && code <= 0x39) ||
    (code >= 0x41 && code <= 0x5a) ||
    (code >= 0x61 && code <= 0x7a) ||
    code === 0x5f
  );
}

function findEmojiRanges(
  content,
  state,
  enableShortcuts,
  inlineEmoji,
  customEmojiTranslation
) {
  const ranges = [];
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
      ranges.push({ start: i, end: i + match.offset });
      i += match.offset - 1;
    }
  }
  return ranges;
}

function containsEmoji(
  str,
  state,
  emojiUnicodeReplacer,
  enableShortcuts,
  inlineEmoji,
  customEmojiTranslation
) {
  if (!str) {
    return false;
  }
  if (emojiUnicodeReplacer) {
    str = emojiUnicodeReplacer(str);
  }
  for (let i = 0; i < str.length - 1; i++) {
    if (
      matchEmojiAt(
        str,
        i,
        state,
        enableShortcuts,
        inlineEmoji,
        customEmojiTranslation
      )
    ) {
      return true;
    }
  }
  return false;
}

const UNICODE_LETTER_RE = /\p{L}/u;
const WHITESPACE_RE = /\s/;

function maskCensoredRangesNeutral(content, ranges) {
  const parts = [];
  let lastPos = 0;

  for (const { start, end } of ranges) {
    if (start > lastPos) {
      parts.push(content.slice(lastPos, start));
    }
    const clampedStart = Math.max(start, lastPos);
    if (end > clampedStart) {
      let masked = "";
      for (let i = clampedStart; i < end; i++) {
        const code = content.charCodeAt(i);
        if (
          (code >= 0x61 && code <= 0x7a) ||
          (code >= 0x41 && code <= 0x5a) ||
          (code >= 0x30 && code <= 0x39)
        ) {
          masked += "_";
        } else if (code === 0x5f) {
          masked += "a";
        } else if (code >= 0x4e00 && code <= 0x9fff) {
          masked += code === 0x9fff ? "\u4e00" : String.fromCharCode(code + 1);
        } else if (
          code >= 0xd800 &&
          code <= 0xdbff &&
          i + 1 < end &&
          content.charCodeAt(i + 1) >= 0xdc00 &&
          content.charCodeAt(i + 1) <= 0xdfff
        ) {
          const pair = content.slice(i, i + 2);
          if (UNICODE_LETTER_RE.test(pair)) {
            masked +=
              content.codePointAt(i) === 0x10400 ? "\u{10401}" : "\u{10400}";
          } else {
            masked += CENSOR_CHAR + CENSOR_CHAR;
          }
          i++;
        } else {
          const ch = content[i];
          if (WHITESPACE_RE.test(ch)) {
            masked += ch === "\n" || ch === "\r" ? ch : " ";
          } else if (UNICODE_LETTER_RE.test(ch)) {
            masked += code === 0x00e0 ? "\u00e1" : "\u00e0";
          } else {
            masked += code === 0x25a0 ? "\u25a1" : CENSOR_CHAR;
          }
        }
      }
      parts.push(masked);
      lastPos = end;
    }
  }

  parts.push(content.slice(lastPos));
  return parts.join("");
}

function analyzeContextualAssertions(source) {
  let hasWordBoundary = false;
  let hasLookaround = false;
  let inCharClass = false;
  for (let i = 0; i < source.length; i++) {
    const ch = source[i];
    if (ch === "\\") {
      if (!inCharClass && (source[i + 1] === "b" || source[i + 1] === "B")) {
        hasWordBoundary = true;
      }
      i++;
      continue;
    }
    if (inCharClass) {
      if (ch === "]") {
        inCharClass = false;
      }
      continue;
    }
    if (ch === "[") {
      inCharClass = true;
      continue;
    }
    if (ch === "(" && source[i + 1] === "?") {
      const next = source[i + 2];
      if (
        next === "=" ||
        next === "!" ||
        (next === "<" && (source[i + 3] === "=" || source[i + 3] === "!"))
      ) {
        hasLookaround = true;
        break;
      }
    }
  }
  return { hasWordBoundary, hasLookaround };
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

    let neutralMasked = null;
    let emojiRanges = null;
    let anyReplaced = false;
    const getEmojiRanges = () => {
      if (emojiRanges === null) {
        emojiRanges = findEmojiRanges(
          content,
          state,
          enableShortcuts,
          inlineEmoji,
          customEmojiTranslation
        );
      }
      return emojiRanges;
    };

    for (const {
      regex,
      hasWordBoundary,
      hasLookaround,
      replacement,
      unicode,
    } of watchedWordReplacers) {
      let replacementHasEmoji = null;
      const getReplacementHasEmoji = () => {
        if (replacementHasEmoji === null) {
          replacementHasEmoji = containsEmoji(
            replacement,
            state,
            emojiUnicodeReplacer,
            enableShortcuts,
            inlineEmoji,
            customEmojiTranslation
          );
        }
        return replacementHasEmoji;
      };

      if (
        censoredRanges &&
        hasLookaround &&
        !getReplacementHasEmoji() &&
        getEmojiRanges().length === 0
      ) {
        continue;
      }

      const matches = findReplacerMatches(regex, content, unicode);
      if (matches.length === 0) {
        continue;
      }

      let neutralMatches = null;
      const parts = [];
      const nextCensoredRanges = censoredRanges ? [] : null;
      let lastPos = 0;
      let checkIdx = 0;
      let emojiIdx = 0;
      let neutralIdx = 0;
      let cIdx = 0;
      let delta = 0;
      for (const {
        fullStart,
        fullEnd,
        start: matchIndex,
        end: matchEnd,
      } of matches) {
        if (matchIndex < lastPos) {
          continue;
        }

        if (censoredRanges) {
          while (
            checkIdx < censoredRanges.length &&
            censoredRanges[checkIdx].end <= fullStart
          ) {
            checkIdx++;
          }
          if (
            checkIdx < censoredRanges.length &&
            censoredRanges[checkIdx].start < fullEnd
          ) {
            continue;
          }

          let needsContextualCheck = hasLookaround;
          if (!needsContextualCheck && hasWordBoundary) {
            needsContextualCheck =
              (checkIdx > 0 &&
                censoredRanges[checkIdx - 1].end === fullStart &&
                isAsciiWordChar(content[fullStart - 1])) ||
              (checkIdx < censoredRanges.length &&
                censoredRanges[checkIdx].start === fullEnd &&
                isAsciiWordChar(content[fullEnd]));
          }

          if (needsContextualCheck) {
            let involvesEmoji = getReplacementHasEmoji();
            if (!involvesEmoji) {
              const ranges = getEmojiRanges();
              while (
                emojiIdx < ranges.length &&
                ranges[emojiIdx].end <= matchIndex
              ) {
                emojiIdx++;
              }
              if (emojiIdx < ranges.length) {
                involvesEmoji =
                  matchIndex < matchEnd
                    ? ranges[emojiIdx].start < matchEnd
                    : ranges[emojiIdx].start < matchIndex;
              }
            }

            if (!involvesEmoji) {
              continue;
            }

            if (neutralMatches === null) {
              neutralMasked =
                neutralMasked ??
                maskCensoredRangesNeutral(content, censoredRanges);
              neutralMatches = findReplacerMatches(
                regex,
                neutralMasked,
                unicode
              );
            }
            neutralIdx = advanceMatchCursor(
              neutralMatches,
              neutralIdx,
              matchIndex,
              matchEnd
            );
            if (
              !hasExactMatchAt(neutralMatches, neutralIdx, matchIndex, matchEnd)
            ) {
              continue;
            }
          }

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
        neutralMasked = null;
        emojiRanges = null;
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
    const flags = unicode ? "gu" : "g";
    const replacers = md.options.discourse.watchedWordsReplace
      ? Object.entries(md.options.discourse.watchedWordsReplace).map(
          ([regexpString, options]) => {
            const assertions = unicode
              ? { hasWordBoundary: false, hasLookaround: false }
              : analyzeContextualAssertions(regexpString);
            return {
              regex: new RegExp(regexpString, flags),
              hasWordBoundary: assertions.hasWordBoundary,
              hasLookaround: assertions.hasLookaround,
              replacement: options.replacement ?? "",
              unicode,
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
        ? censorFn(censoredRegexps, CENSOR_CHAR)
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
