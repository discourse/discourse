import { censorRangesFn } from "pretty-text/censored-words";
import { buildEmojiUrl, isCustomEmoji } from "pretty-text/emoji";
import { translations } from "pretty-text/emoji/data";
import {
  buildWatchedWordReplacers,
  findReplacerMatches,
} from "../watched-word-replacer.js";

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

function adjustRangesForRemovals(ranges, removals) {
  if (!ranges?.length || removals.length === 0) {
    return ranges;
  }

  const next = [];
  let rIdx = 0;
  let delta = 0;

  for (const { start: remStart, end: remEnd } of removals) {
    while (rIdx < ranges.length && ranges[rIdx].end <= remStart) {
      const range = ranges[rIdx];
      next.push({
        ...range,
        start: range.start + delta,
        end: range.end + delta,
      });
      rIdx++;
    }

    while (rIdx < ranges.length && ranges[rIdx].start < remEnd) {
      const range = ranges[rIdx];
      if (range.start < remStart) {
        next.push({
          ...range,
          start: range.start + delta,
          end: remStart + delta,
        });
      }
      if (range.end > remEnd) {
        ranges[rIdx] = { ...range, start: remEnd };
        break;
      }
      rIdx++;
    }

    delta -= remEnd - remStart;
  }

  while (rIdx < ranges.length) {
    const range = ranges[rIdx];
    next.push({
      ...range,
      start: range.start + delta,
      end: range.end + delta,
    });
    rIdx++;
  }

  return next;
}

function stripDeniedEmojis(
  content,
  emojiDenyList,
  {
    censoredRanges = null,
    replacedRanges = null,
    htmlSpans = null,
    trackIndexMap = false,
  } = {}
) {
  if (!content || !emojiDenyList?.length) {
    return {
      content,
      indexMap: null,
      censoredRanges,
      replacedRanges,
      htmlSpans,
    };
  }

  let stripped = content;
  let indexMap = null;
  let currentCensored = censoredRanges;
  let currentReplaced = replacedRanges;
  let currentHtml = htmlSpans;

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
    const removals = [];
    let lastPos = 0;

    while (idx !== -1) {
      const tokenEnd = idx + tokenLen;
      removals.push({ start: idx, end: tokenEnd });
      parts.push(stripped.slice(lastPos, idx));
      if (nextMap) {
        for (let k = lastPos; k < idx; k++) {
          nextMap.push(indexMap[k]);
        }
      }

      lastPos = tokenEnd;
      idx = stripped.indexOf(token, lastPos);
    }

    currentCensored = adjustRangesForRemovals(currentCensored, removals);
    currentReplaced = adjustRangesForRemovals(currentReplaced, removals);
    currentHtml = adjustRangesForRemovals(currentHtml, removals);

    parts.push(stripped.slice(lastPos));
    if (nextMap) {
      for (let k = lastPos; k < stripped.length; k++) {
        nextMap.push(indexMap[k]);
      }
    }

    stripped = parts.join("");
    indexMap = nextMap;
  }

  return {
    content: stripped,
    indexMap,
    censoredRanges: currentCensored,
    replacedRanges: currentReplaced,
    htmlSpans: currentHtml,
  };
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

function mergeBlockedRanges(censoredRanges, htmlSpans) {
  if (!htmlSpans?.length) {
    return censoredRanges;
  }
  if (!censoredRanges?.length) {
    return htmlSpans;
  }
  const merged = [];
  let i = 0;
  let j = 0;
  while (i < censoredRanges.length && j < htmlSpans.length) {
    if (censoredRanges[i].start <= htmlSpans[j].start) {
      merged.push(censoredRanges[i++]);
    } else {
      merged.push(htmlSpans[j++]);
    }
  }
  while (i < censoredRanges.length) {
    merged.push(censoredRanges[i++]);
  }
  while (j < htmlSpans.length) {
    merged.push(htmlSpans[j++]);
  }
  return merged;
}

function sliceRangesForSegment(ranges, cursor, segStart, segEnd) {
  if (!ranges?.length) {
    return { sliced: null, nextCursor: cursor };
  }

  let idx = cursor;
  while (idx < ranges.length && ranges[idx].end <= segStart) {
    idx++;
  }

  let sliced = null;
  let k = idx;
  while (k < ranges.length && ranges[k].start < segEnd) {
    const rangeStart = Math.max(ranges[k].start, segStart) - segStart;
    const rangeEnd = Math.min(ranges[k].end, segEnd) - segStart;
    if (rangeStart < rangeEnd) {
      sliced = sliced || [];
      sliced.push({ start: rangeStart, end: rangeEnd });
    }
    if (ranges[k].end <= segEnd) {
      idx = k + 1;
    }
    k++;
  }

  return { sliced, nextCursor: idx };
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
  let replacedRanges = [];
  let htmlSpans = [];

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
      html,
      unicode,
      rightContext,
    } of watchedWordReplacers) {
      const blockedRanges = mergeBlockedRanges(censoredRanges, htmlSpans);
      const matches = findReplacerMatches(
        regex,
        content,
        unicode,
        rightContext,
        blockedRanges
      );
      if (matches.length === 0) {
        continue;
      }

      const spliceText = html ? "\n" : replacement;
      const parts = [];
      const nextCensored = censoredRanges ? [] : null;
      const nextHtml = [];
      const nextReplaced = [];
      let lastPos = 0;
      let cIdx = 0;
      let hIdx = 0;
      let rIdx = 0;
      let delta = 0;

      for (const { start: matchIndex, end: matchEnd } of matches) {
        if (matchIndex < lastPos) {
          continue;
        }

        if (nextCensored) {
          while (
            cIdx < censoredRanges.length &&
            censoredRanges[cIdx].end <= matchIndex
          ) {
            nextCensored.push({
              start: censoredRanges[cIdx].start + delta,
              end: censoredRanges[cIdx].end + delta,
            });
            cIdx++;
          }
        }

        while (hIdx < htmlSpans.length && htmlSpans[hIdx].end <= matchIndex) {
          nextHtml.push({
            start: htmlSpans[hIdx].start + delta,
            end: htmlSpans[hIdx].end + delta,
            html: htmlSpans[hIdx].html,
          });
          hIdx++;
        }

        while (
          rIdx < replacedRanges.length &&
          replacedRanges[rIdx].end <= matchIndex
        ) {
          nextReplaced.push({
            start: replacedRanges[rIdx].start + delta,
            end: replacedRanges[rIdx].end + delta,
          });
          rIdx++;
        }
        while (
          rIdx < replacedRanges.length &&
          replacedRanges[rIdx].start < matchEnd
        ) {
          const range = replacedRanges[rIdx];
          if (range.start < matchIndex) {
            nextReplaced.push({
              start: range.start + delta,
              end: matchIndex + delta,
            });
          }
          if (range.end > matchEnd) {
            replacedRanges[rIdx] = { start: matchEnd, end: range.end };
            break;
          }
          rIdx++;
        }

        parts.push(content.slice(lastPos, matchIndex), spliceText);
        const newStart = matchIndex + delta;
        const newEnd = newStart + spliceText.length;
        if (html) {
          nextHtml.push({ start: newStart, end: newEnd, html: replacement });
        } else if (spliceText.length > 0) {
          nextReplaced.push({ start: newStart, end: newEnd });
        }

        lastPos = matchEnd;
        delta += spliceText.length - (matchEnd - matchIndex);
      }

      if (nextCensored) {
        while (cIdx < censoredRanges.length) {
          nextCensored.push({
            start: censoredRanges[cIdx].start + delta,
            end: censoredRanges[cIdx].end + delta,
          });
          cIdx++;
        }
        censoredRanges = nextCensored;
      }

      while (hIdx < htmlSpans.length) {
        nextHtml.push({
          start: htmlSpans[hIdx].start + delta,
          end: htmlSpans[hIdx].end + delta,
          html: htmlSpans[hIdx].html,
        });
        hIdx++;
      }
      htmlSpans = nextHtml;

      while (rIdx < replacedRanges.length) {
        nextReplaced.push({
          start: replacedRanges[rIdx].start + delta,
          end: replacedRanges[rIdx].end + delta,
        });
        rIdx++;
      }
      replacedRanges = nextReplaced;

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
      replacedRanges,
      htmlSpans,
    });
    content = stripped.content;
    censoredRanges = stripped.censoredRanges;
    replacedRanges = stripped.replacedRanges;
    htmlSpans = stripped.htmlSpans;
  }

  let end = content.length;
  let cRangeIdx = 0;
  let rRangeIdx = 0;

  const createTextToken = (segStart, segEnd) => {
    const text = new state.Token("text", "", 0);
    text.content = content.slice(segStart, segEnd);

    const censoredSlice = sliceRangesForSegment(
      censoredRanges,
      cRangeIdx,
      segStart,
      segEnd
    );
    cRangeIdx = censoredSlice.nextCursor;
    if (censoredSlice.sliced) {
      text._censoredRanges = censoredSlice.sliced;
    }

    const replacedSlice = sliceRangesForSegment(
      replacedRanges,
      rRangeIdx,
      segStart,
      segEnd
    );
    rRangeIdx = replacedSlice.nextCursor;
    if (replacedSlice.sliced) {
      text._replacedRanges = replacedSlice.sliced;
    }

    return text;
  };

  let htmlIdx = 0;
  for (let i = 0; i < content.length; i++) {
    if (htmlIdx < htmlSpans.length && i === htmlSpans[htmlIdx].start) {
      result = result || [];

      if (i - start > 0) {
        result.push(createTextToken(start, i));
      }

      const htmlToken = new state.Token("html_inline", "", 0);
      htmlToken.content = htmlSpans[htmlIdx].html;
      htmlToken._skipCensor = true;
      result.push(htmlToken);

      end = start = htmlSpans[htmlIdx].end;
      i = end - 1;
      htmlIdx++;
      continue;
    }

    if (i >= content.length - 1) {
      break;
    }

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
    const watchedWordReplacers = buildWatchedWordReplacers(
      md.options.discourse.watchedWordsReplace,
      unicode
    );
    const censoredRegexps = md.options.discourse.censoredRegexp;
    const censor =
      md.options.discourse.features.censored &&
      watchedWordReplacers &&
      Array.isArray(censoredRegexps) &&
      censoredRegexps.length > 0
        ? censorRangesFn(censoredRegexps)
        : null;

    md.core.ruler.push("emoji", (state) => {
      const blockTokens = state.tokens;
      for (let j = 0, l = blockTokens.length; j < l; j++) {
        if (blockTokens[j].type !== "inline") {
          continue;
        }

        const tokens = blockTokens[j].children;
        let replacements = null;
        let autoLinkLevel = 0;
        let markdownLinkLevel = 0;

        for (let i = tokens.length - 1; i >= 0; i--) {
          const token = tokens[i];
          if (token.type === "link_open" || token.type === "link_close") {
            if (token.info === "auto") {
              autoLinkLevel -= token.nesting;
            } else {
              markdownLinkLevel -= token.nesting;
            }
            continue;
          }

          if (token.type === "text" && autoLinkLevel === 0) {
            const allowWatchedWords = markdownLinkLevel === 0;
            const split = applyEmoji(
              token.content,
              state,
              md.options.discourse.emojiUnicodeReplacer,
              md.options.discourse.features.emojiShortcuts,
              md.options.discourse.features.inlineEmoji,
              md.options.discourse.customEmojiTranslation,
              allowWatchedWords ? watchedWordReplacers : null,
              allowWatchedWords ? censor : null,
              md.options.discourse.emojiDenyList
            );
            if (split) {
              replacements ||= new Map();
              replacements.set(i, split);
            }
          }
        }

        if (replacements) {
          blockTokens[j].children =
            md.options.discourse.helpers.applyReplacements(
              tokens,
              replacements
            );
        }
      }
    });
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
