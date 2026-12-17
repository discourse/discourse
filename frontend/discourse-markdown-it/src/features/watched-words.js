import {
  applyEmojiToContent,
  applyOnlyEmojiClassToTokens,
  stripOnlyEmojiClass,
} from "./emoji.js";

const MAX_MATCHES = 100;

function emojiTokenCode(token) {
  if (token.type !== "emoji") {
    return null;
  }

  if (token.meta?.source) {
    return token.meta.source;
  }

  if (!token.attrs) {
    return null;
  }

  for (const [name, value] of token.attrs) {
    if (name === "title" || name === "alt") {
      return value;
    }
  }

  return null;
}

function inspectEmojiOverlap(matchStart, matchEnd, emojiSpans) {
  let lo = 0;
  let hi = emojiSpans.length;
  while (lo < hi) {
    const mid = Math.floor((lo + hi) / 2);
    if (emojiSpans[mid].end <= matchStart) {
      lo = mid + 1;
    } else {
      hi = mid;
    }
  }

  if (lo === emojiSpans.length || emojiSpans[lo].start >= matchEnd) {
    return { overlaps: false, partial: false, cutSpan: null };
  }

  if (emojiSpans[lo].start < matchStart || emojiSpans[lo].end > matchEnd) {
    return {
      overlaps: true,
      partial: true,
      cutSpan: emojiSpans[lo],
      firstSpan: emojiSpans[lo],
    };
  }

  let lastLo = lo;
  let lastHi = emojiSpans.length - 1;
  while (lastLo < lastHi) {
    const mid = Math.floor((lastLo + lastHi + 1) / 2);
    if (emojiSpans[mid].start < matchEnd) {
      lastLo = mid;
    } else {
      lastHi = mid - 1;
    }
  }

  if (emojiSpans[lastLo].end > matchEnd) {
    return {
      overlaps: true,
      partial: true,
      cutSpan: emojiSpans[lastLo],
      firstSpan: emojiSpans[lo],
    };
  }

  return { overlaps: true, partial: false, cutSpan: null, firstSpan: null };
}

function emitRange(nodes, segments, cursor, from, to, level, state) {
  if (from >= to) {
    return;
  }

  while (cursor.index < segments.length && segments[cursor.index].end <= from) {
    cursor.index++;
  }

  for (let i = cursor.index; i < segments.length; i++) {
    const seg = segments[i];
    if (seg.start >= to) {
      break;
    }

    if (seg.isEmoji) {
      nodes.push(seg.token);
    } else {
      const sliceStart = Math.max(from, seg.start) - seg.start;
      const sliceEnd = Math.min(to, seg.end) - seg.start;
      pushTextToken(
        nodes,
        seg.token.content.slice(sliceStart, sliceEnd),
        level,
        state
      );
    }

    if (seg.end <= to) {
      cursor.index = i + 1;
    }
  }
}

function pushTextToken(nodes, content, level, state) {
  if (!content) {
    return;
  }

  const previous = nodes[nodes.length - 1];
  if (previous && previous.type === "text" && previous.level === level) {
    previous.content += content;
    return;
  }

  const token = new state.Token("text", "", 0);
  token.content = content;
  token.level = level;
  nodes.push(token);
}

function compileWatchedWordRegexp(regexpString, options) {
  return new RegExp(regexpString, options.case_sensitive ? "gu" : "gui");
}

function isLinkOpen(str) {
  return /^<a[>\s]/i.test(str);
}

function isLinkClose(str) {
  return /^<\/a\s*>/i.test(str);
}

function advanceCodePoint(text, index) {
  if (index >= text.length) {
    return index + 1;
  }

  return index + (text.codePointAt(index) > 0xffff ? 2 : 1);
}

function stepBackCodePoint(text, index) {
  if (index <= 0) {
    return 0;
  }

  const prev = index - 1;
  if (
    prev > 0 &&
    text.charCodeAt(prev) >= 0xdc00 &&
    text.charCodeAt(prev) <= 0xdfff &&
    text.charCodeAt(prev - 1) >= 0xd800 &&
    text.charCodeAt(prev - 1) <= 0xdbff
  ) {
    return prev - 1;
  }

  return prev;
}

function alignToCodePoint(text, pos, minExclusive, maxExclusive) {
  if (
    pos > 0 &&
    pos < text.length &&
    text.charCodeAt(pos) >= 0xdc00 &&
    text.charCodeAt(pos) <= 0xdfff &&
    text.charCodeAt(pos - 1) >= 0xd800 &&
    text.charCodeAt(pos - 1) <= 0xdbff
  ) {
    if (pos - 1 > minExclusive) {
      return pos - 1;
    }
    if (pos + 1 < maxExclusive) {
      return pos + 1;
    }
  }

  return pos;
}

function compareMatches(a, b) {
  return (
    a.index - b.index ||
    a.matcherIndex - b.matcherIndex ||
    b.text.length - a.text.length
  );
}

function rewindToThreshold(text, pattern, matchIndex, end, threshold) {
  if (end > threshold) {
    const prevBoundary = stepBackCodePoint(text, threshold);
    const rewind = matchIndex < prevBoundary ? prevBoundary : threshold;
    if (rewind > matchIndex) {
      pattern.lastIndex = rewind;
    }
  }
}

function advancePastNonLeadingCut(text, pattern, matchIndex, cutSpan) {
  let nextPos;
  if (matchIndex < cutSpan.start) {
    nextPos = cutSpan.start;
  } else {
    const afterSpan = stepBackCodePoint(text, cutSpan.end);
    nextPos = afterSpan > matchIndex ? afterSpan : cutSpan.end;
  }
  if (nextPos > matchIndex) {
    pattern.lastIndex = nextPos;
  }
}

function findMatchBeforeCut(
  text,
  matcher,
  matchStart,
  minIndex,
  firstSpan,
  cutSpan,
  emojiSpans,
  blockedNonEmojiEnd
) {
  const pattern = matcher.pattern;
  const savedLastIndex = pattern.lastIndex;

  let limitSpan = cutSpan;
  let remainingFirstSpan = firstSpan;
  let attempts = 0;
  let result = null;

  while (limitSpan && limitSpan.start > minIndex && attempts <= 3) {
    const cutStart = limitSpan.start;
    const onePast = advanceCodePoint(text, cutStart);
    const sliceEnd = onePast < limitSpan.end ? onePast : cutStart;
    const prefix = text.slice(0, sliceEnd);
    pattern.lastIndex = matchStart;

    let hitEarlierSpan = null;
    let match;
    while ((match = pattern.exec(prefix)) !== null) {
      const index = match.index + match[0].indexOf(match[1]);
      const end = index + match[1].length;

      if (match[0].length === 0) {
        pattern.lastIndex = advanceCodePoint(prefix, match.index);
      }

      if (index < minIndex) {
        rewindToThreshold(prefix, pattern, match.index, end, minIndex);
        continue;
      }

      let overlapsEmoji = false;
      if (emojiSpans && emojiSpans.length > 0) {
        const overlap = inspectEmojiOverlap(index, end, emojiSpans);
        if (overlap.partial) {
          const innerCut = overlap.cutSpan;
          if (index < innerCut.start && innerCut.start < cutStart) {
            hitEarlierSpan = innerCut;
            break;
          }
          advancePastNonLeadingCut(prefix, pattern, match.index, innerCut);
          continue;
        }
        overlapsEmoji = overlap.overlaps;
      }

      if (
        !overlapsEmoji &&
        blockedNonEmojiEnd > 0 &&
        index < blockedNonEmojiEnd
      ) {
        rewindToThreshold(
          prefix,
          pattern,
          match.index,
          end,
          blockedNonEmojiEnd
        );
        continue;
      }

      result = {
        match: {
          index,
          text: match[1],
          replacement: matcher.replacement,
          link: matcher.link,
          html: matcher.html,
          matcherIndex: matcher.matcherIndex,
          overlapsEmoji,
        },
        nextSearchPos: pattern.lastIndex,
      };
      break;
    }

    if (result || !hitEarlierSpan) {
      break;
    }

    attempts++;
    if (
      attempts >= 2 &&
      remainingFirstSpan &&
      remainingFirstSpan.start > minIndex &&
      remainingFirstSpan.start < hitEarlierSpan.start
    ) {
      limitSpan = remainingFirstSpan;
      remainingFirstSpan = null;
    } else {
      limitSpan = hitEarlierSpan;
    }
  }

  pattern.lastIndex = savedLastIndex;
  return result;
}

function advancePastPartialCut(text, matcher, matchStart, cutSpan, emojiSpans) {
  const pattern = matcher.pattern;
  const prevBoundary = stepBackCodePoint(text, cutSpan.start);
  const jumpPos = matchStart < prevBoundary ? prevBoundary : cutSpan.start;
  const firstStep = advanceCodePoint(text, matchStart);
  if (firstStep >= jumpPos) {
    return jumpPos;
  }

  const probe = (pos) => {
    pattern.lastIndex = pos;
    const m = pattern.exec(text);
    if (!m) {
      return { sameCut: false, matchIndex: text.length };
    }
    const mIndex = m.index + m[0].indexOf(m[1]);
    const mEnd = mIndex + m[1].length;
    if (mIndex >= cutSpan.start) {
      return { sameCut: false, matchIndex: m.index };
    }
    const ov = inspectEmojiOverlap(mIndex, mEnd, emojiSpans);
    return {
      sameCut: ov.partial && ov.cutSpan === cutSpan,
      matchIndex: m.index,
    };
  };

  let lo = matchStart;
  let hi;
  let step = 1;

  while (true) {
    const nextPos =
      step === 1
        ? advanceCodePoint(text, lo)
        : alignToCodePoint(text, Math.min(lo + step, jumpPos), lo, jumpPos + 1);
    if (nextPos >= jumpPos) {
      hi = jumpPos;
      break;
    }

    const res = probe(nextPos);
    if (!res.sameCut || (step > 1 && res.matchIndex > nextPos)) {
      hi = nextPos;
      break;
    }

    if (res.matchIndex >= jumpPos) {
      return cutSpan.start;
    }

    const stride = step === 1 ? Math.max(1, res.matchIndex - lo) : step;
    lo = res.matchIndex;
    step = stride * 2;
  }

  while (advanceCodePoint(text, lo) < hi) {
    let mid = alignToCodePoint(text, Math.floor((lo + hi) / 2), lo, hi);
    if (mid <= lo || mid >= hi) {
      mid = advanceCodePoint(text, lo);
    }
    const res = probe(mid);
    if (res.sameCut && res.matchIndex < hi) {
      lo = res.matchIndex;
    } else {
      hi = mid;
    }
  }

  return hi;
}

function nextPatternMatch(
  text,
  matcher,
  searchPos,
  minIndex,
  emojiSpans,
  blockedNonEmojiEnd = 0
) {
  const pattern = matcher.pattern;
  pattern.lastIndex = searchPos;

  let checkedCutSpan = null;
  let bestBeforeCut = null;

  let match;
  while ((match = pattern.exec(text)) !== null) {
    const index = match.index + match[0].indexOf(match[1]);
    const end = index + match[1].length;

    if (bestBeforeCut && index > bestBeforeCut.match.index) {
      return bestBeforeCut;
    }

    if (match[0].length === 0) {
      pattern.lastIndex = advanceCodePoint(text, match.index);
    }

    if (index < minIndex) {
      rewindToThreshold(text, pattern, match.index, end, minIndex);
      continue;
    }

    let overlapsEmoji = false;
    if (emojiSpans && emojiSpans.length > 0) {
      const overlap = inspectEmojiOverlap(index, end, emojiSpans);
      if (overlap.partial) {
        const cutSpan = overlap.cutSpan;
        if (index < cutSpan.start) {
          if (checkedCutSpan !== cutSpan) {
            checkedCutSpan = cutSpan;
            const beforeCut = findMatchBeforeCut(
              text,
              matcher,
              match.index,
              minIndex,
              overlap.firstSpan,
              cutSpan,
              emojiSpans,
              blockedNonEmojiEnd
            );
            if (beforeCut) {
              if (beforeCut.match.index <= index) {
                return beforeCut;
              }
              if (
                !bestBeforeCut ||
                beforeCut.match.index < bestBeforeCut.match.index
              ) {
                bestBeforeCut = beforeCut;
              }
            }
          }

          const nextPos = advancePastPartialCut(
            text,
            matcher,
            match.index,
            cutSpan,
            emojiSpans
          );
          if (nextPos > match.index) {
            pattern.lastIndex = nextPos;
          }
          continue;
        }

        advancePastNonLeadingCut(text, pattern, match.index, cutSpan);
        continue;
      }
      overlapsEmoji = overlap.overlaps;
    }

    if (
      !overlapsEmoji &&
      blockedNonEmojiEnd > 0 &&
      index < blockedNonEmojiEnd
    ) {
      rewindToThreshold(text, pattern, match.index, end, blockedNonEmojiEnd);
      continue;
    }

    return {
      match: {
        index,
        text: match[1],
        replacement: matcher.replacement,
        link: matcher.link,
        html: matcher.html,
        matcherIndex: matcher.matcherIndex,
        overlapsEmoji,
      },
      nextSearchPos: pattern.lastIndex,
    };
  }

  return bestBeforeCut;
}

function createMatcherStream(text, matcher, minIndex, emojiSpans) {
  if (!matcher.word.test(text)) {
    return null;
  }

  const startPos = minIndex > 0 ? stepBackCodePoint(text, minIndex) : 0;
  const first = nextPatternMatch(text, matcher, startPos, minIndex, emojiSpans);
  if (!first) {
    return null;
  }

  return {
    current: first.match,
    nextSearchPos: first.nextSearchPos,
    link: matcher.link,
    advance(nextMinIndex, isWinner, blockedNonEmojiEnd = 0) {
      const searchPos = isWinner
        ? this.nextSearchPos
        : stepBackCodePoint(text, nextMinIndex);
      const next = nextPatternMatch(
        text,
        matcher,
        searchPos,
        nextMinIndex,
        emojiSpans,
        blockedNonEmojiEnd
      );
      this.current = next ? next.match : null;
      this.nextSearchPos = next ? next.nextSearchPos : text.length;
    },
  };
}

function findSegmentMatches(
  text,
  replaceMatchers,
  linkMatchers,
  cache,
  minIndex = 0,
  linkLimit = MAX_MATCHES
) {
  const canUseCache = minIndex === 0 && linkLimit === MAX_MATCHES;
  if (canUseCache && cache.has(text)) {
    return cache.get(text);
  }

  const streams = [];
  for (const matcher of replaceMatchers) {
    const stream = createMatcherStream(text, matcher, minIndex, null);
    if (stream) {
      streams.push(stream);
    }
  }
  if (linkLimit > 0) {
    for (const matcher of linkMatchers) {
      const stream = createMatcherStream(text, matcher, minIndex, null);
      if (stream) {
        streams.push(stream);
      }
    }
  }

  const matches = [];
  let replaceCount = 0;
  let linkCount = 0;

  while (streams.length > 0) {
    let bestIdx = 0;
    for (let i = 1; i < streams.length; i++) {
      if (compareMatches(streams[i].current, streams[bestIdx].current) < 0) {
        bestIdx = i;
      }
    }

    const best = streams[bestIdx].current;
    matches.push(best);
    if (best.link) {
      linkCount++;
    } else {
      replaceCount++;
    }

    const lastPos = best.index + best.text.length;
    const hitLimit = best.link
      ? linkCount >= linkLimit
      : replaceCount >= MAX_MATCHES;

    if (hitLimit) {
      for (let i = streams.length - 1; i >= 0; i--) {
        if (streams[i].link === best.link) {
          streams.splice(i, 1);
        } else if (streams[i].current.index < lastPos) {
          streams[i].advance(lastPos, false);
          if (!streams[i].current) {
            streams.splice(i, 1);
          }
        }
      }
    } else {
      streams[bestIdx].advance(lastPos, true);
      for (let i = streams.length - 1; i >= 0; i--) {
        if (i !== bestIdx && streams[i].current.index < lastPos) {
          streams[i].advance(lastPos, false);
        }
        if (!streams[i].current) {
          streams.splice(i, 1);
        }
      }
    }
  }

  if (canUseCache) {
    cache.set(text, matches);
  }
  return matches;
}

function createLinkSegmentStream(segments, linkMatchers, linkCache) {
  let segIndex = -1;
  let queue = [];
  let queueIdx = 0;
  let activeSeg = null;
  let segAcceptedLinks = 0;

  const loadSegment = (idx, minLocalIndex, remainingLinks) => {
    const seg = segments[idx];
    const segMatches =
      remainingLinks > 0
        ? findSegmentMatches(
            seg.token.content,
            [],
            linkMatchers,
            linkCache,
            minLocalIndex,
            remainingLinks
          )
        : [];

    activeSeg = seg;
    queue = segMatches.map((m) => ({
      index: seg.start + m.index,
      text: m.text,
      replacement: m.replacement,
      link: true,
      html: m.html,
      matcherIndex: m.matcherIndex,
      overlapsEmoji: false,
    }));
    queueIdx = 0;
  };

  const pullNext = (minIndex, isWinner) => {
    if (isWinner && activeSeg) {
      segAcceptedLinks++;
    }

    if (activeSeg && segAcceptedLinks >= MAX_MATCHES) {
      queue = [];
      queueIdx = 0;
    } else if (
      !isWinner &&
      activeSeg &&
      activeSeg.start < minIndex &&
      minIndex < activeSeg.end
    ) {
      loadSegment(
        segIndex,
        minIndex - activeSeg.start,
        MAX_MATCHES - segAcceptedLinks
      );
    } else if (queueIdx < queue.length) {
      queueIdx++;
    }

    while (true) {
      while (queueIdx < queue.length && queue[queueIdx].index < minIndex) {
        queueIdx++;
      }

      if (queueIdx < queue.length) {
        return queue[queueIdx];
      }

      segIndex++;
      segAcceptedLinks = 0;
      while (segIndex < segments.length && segments[segIndex].isEmoji) {
        segIndex++;
      }

      if (segIndex >= segments.length) {
        activeSeg = null;
        return null;
      }

      const seg = segments[segIndex];
      if (seg.end <= minIndex) {
        continue;
      }

      const minLocalIndex = seg.start < minIndex ? minIndex - seg.start : 0;
      loadSegment(segIndex, minLocalIndex, MAX_MATCHES);
    }
  };

  const first = pullNext(0, false);
  if (!first) {
    return null;
  }

  return {
    current: first,
    link: true,
    advance(minIndex, isWinner) {
      this.current = pullNext(minIndex, isWinner);
    },
  };
}

function findAllMatches(
  text,
  segments,
  replaceMatchers,
  linkMatchers,
  emojiSpans,
  cache,
  linkCache
) {
  if (emojiSpans.length === 0) {
    return findSegmentMatches(text, replaceMatchers, linkMatchers, cache);
  }

  const streams = [];
  for (const matcher of replaceMatchers) {
    const stream = createMatcherStream(text, matcher, 0, emojiSpans);
    if (stream) {
      streams.push(stream);
    }
  }

  if (linkMatchers.length > 0) {
    const linkStream = createLinkSegmentStream(
      segments,
      linkMatchers,
      linkCache
    );
    if (linkStream) {
      streams.push(linkStream);
    }
  }

  const matches = [];
  let segCursor = 0;
  let countSegIdx = -1;
  let segReplaceCount = 0;
  let blockedNonEmojiEnd = 0;

  while (streams.length > 0) {
    let bestIdx = 0;
    for (let i = 1; i < streams.length; i++) {
      if (compareMatches(streams[i].current, streams[bestIdx].current) < 0) {
        bestIdx = i;
      }
    }

    const best = streams[bestIdx].current;
    matches.push(best);
    const lastPos = best.index + best.text.length;

    if (!best.link && !best.overlapsEmoji) {
      while (
        segCursor < segments.length &&
        segments[segCursor].end <= best.index
      ) {
        segCursor++;
      }

      if (segCursor < segments.length && !segments[segCursor].isEmoji) {
        if (segCursor !== countSegIdx) {
          countSegIdx = segCursor;
          segReplaceCount = 0;
          blockedNonEmojiEnd = 0;
        }
        segReplaceCount++;
        if (segReplaceCount >= MAX_MATCHES) {
          blockedNonEmojiEnd = segments[segCursor].end;
        }
      }
    }

    streams[bestIdx].advance(
      lastPos,
      true,
      streams[bestIdx].link ? 0 : blockedNonEmojiEnd
    );
    for (let i = streams.length - 1; i >= 0; i--) {
      if (i !== bestIdx) {
        const stream = streams[i];
        const streamBlocked =
          !stream.link &&
          blockedNonEmojiEnd > 0 &&
          !stream.current.overlapsEmoji &&
          stream.current.index < blockedNonEmojiEnd;
        if (stream.current.index < lastPos || streamBlocked) {
          stream.advance(lastPos, false, stream.link ? 0 : blockedNonEmojiEnd);
        }
      }
      if (!streams[i].current) {
        streams.splice(i, 1);
      }
    }
  }

  return matches;
}

// We need this to load after mentions and hashtags which are priority 0
export const priority = 1;

const NONE = 0;
const MENTION = 1;
const HASHTAG_LINK = 2;
const HASHTAG_SPAN = 3;
const HASHTAG_ICON_SPAN = 4;

export function setup(helper) {
  const opts = helper.getOptions();

  helper.registerPlugin((md) => {
    const replaceMatchers = [];
    const linkMatchers = [];
    let matcherIndex = 0;

    if (md.options.discourse.watchedWordsReplace) {
      Object.entries(md.options.discourse.watchedWordsReplace).forEach(
        ([regexpString, options]) => {
          replaceMatchers.push({
            word: new RegExp(options.regexp, options.case_sensitive ? "" : "i"),
            pattern: compileWatchedWordRegexp(regexpString, options),
            replacement: options.replacement ?? "",
            link: false,
            html: options.html,
            matcherIndex: matcherIndex++,
          });
        }
      );
    }

    if (md.options.discourse.watchedWordsLink) {
      Object.entries(md.options.discourse.watchedWordsLink).forEach(
        ([regexpString, options]) => {
          linkMatchers.push({
            word: new RegExp(options.regexp, options.case_sensitive ? "" : "i"),
            pattern: compileWatchedWordRegexp(regexpString, options),
            replacement: options.replacement ?? "",
            link: true,
            matcherIndex: matcherIndex++,
          });
        }
      );
    }

    if (replaceMatchers.length === 0 && linkMatchers.length === 0) {
      return;
    }

    const allowEmojiRuns = replaceMatchers.length > 0;
    const cache = new Map();
    const replaceOnlyCache = new Map();
    const linkCache = new Map();

    const applyWatchedWords = (state) => {
      for (let j = 0, l = state.tokens.length; j < l; j++) {
        if (state.tokens[j].type !== "inline") {
          continue;
        }

        let tokens = state.tokens[j].children;
        const replacements = new Map();

        let htmlLinkLevel = 0;

        // We scan once to mark tokens that must be skipped because they are
        // mentions or hashtags
        let lastType = NONE;
        let currentType = NONE;
        for (let i = 0; i < tokens.length; ++i) {
          const currentToken = tokens[i];

          if (currentToken.type === "mention_open") {
            lastType = MENTION;
          } else if (
            (currentToken.type === "link_open" ||
              currentToken.type === "span_open") &&
            currentToken.attrs &&
            currentToken.attrs.some(
              (attr) =>
                attr[0] === "class" &&
                (attr[1] === "hashtag" ||
                  attr[1] === "hashtag-cooked" ||
                  attr[1] === "hashtag-raw")
            )
          ) {
            lastType =
              currentToken.type === "link_open" ? HASHTAG_LINK : HASHTAG_SPAN;
          }

          if (
            currentToken.type === "span_open" &&
            currentToken.attrs &&
            currentToken.attrs.some(
              (attr) =>
                attr[0] === "class" && attr[1] === "hashtag-icon-placeholder"
            )
          ) {
            currentType = HASHTAG_ICON_SPAN;
          }

          if (lastType !== NONE) {
            currentToken.skipReplace = true;
          }

          if (
            (lastType === MENTION && currentToken.type === "mention_close") ||
            (lastType === HASHTAG_LINK && currentToken.type === "link_close") ||
            (lastType === HASHTAG_SPAN &&
              currentToken.type === "span_close" &&
              currentType !== HASHTAG_ICON_SPAN)
          ) {
            lastType = NONE;
          }
        }

        // We scan from the end, to keep position when new tags added.
        // Use reversed logic in links start/end match
        for (let i = tokens.length - 1; i >= 0; i--) {
          const currentToken = tokens[i];

          // Skip content of markdown links
          if (currentToken.type === "link_close") {
            i--;
            while (
              i >= 0 &&
              (tokens[i].level !== currentToken.level ||
                tokens[i].type !== "link_open")
            ) {
              i--;
            }
            continue;
          }

          // Skip content of html tag links
          if (currentToken.type === "html_inline") {
            if (isLinkOpen(currentToken.content) && htmlLinkLevel > 0) {
              htmlLinkLevel--;
            }

            if (isLinkClose(currentToken.content)) {
              htmlLinkLevel++;
            }
          }

          // Skip content of mentions or hashtags
          if (currentToken.skipReplace) {
            continue;
          }

          if (
            currentToken.type === "text" ||
            (allowEmojiRuns && emojiTokenCode(currentToken))
          ) {
            const runEnd = i;
            let runStart = i;
            const level = currentToken.level;

            if (allowEmojiRuns) {
              while (runStart > 0) {
                const prev = tokens[runStart - 1];
                if (
                  prev.skipReplace ||
                  prev.level !== level ||
                  (prev.type !== "text" && !emojiTokenCode(prev))
                ) {
                  break;
                }
                runStart--;
              }
            }

            i = runStart;

            const segments = [];
            const emojiSpans = [];
            let text = "";

            for (let k = runStart; k <= runEnd; k++) {
              const segToken = tokens[k];
              const code = allowEmojiRuns ? emojiTokenCode(segToken) : null;
              const isEmoji = code !== null;
              const segText = isEmoji ? code : segToken.content;
              const start = text.length;
              const end = start + segText.length;

              segments.push({ start, end, token: segToken, isEmoji });
              if (isEmoji) {
                emojiSpans.push({ start, end });
              }
              text += segText;
            }

            const activeLinkMatchers = htmlLinkLevel === 0 ? linkMatchers : [];
            const activeCache = htmlLinkLevel === 0 ? cache : replaceOnlyCache;
            const matches = findAllMatches(
              text,
              segments,
              replaceMatchers,
              activeLinkMatchers,
              emojiSpans,
              activeCache,
              linkCache
            );

            if (matches.length === 0) {
              continue;
            }

            // Now split string to nodes
            const nodes = [];
            const cursor = { index: 0 };
            let lastPos = 0;

            let token;
            for (let ln = 0; ln < matches.length; ln++) {
              if (matches[ln].index < lastPos) {
                continue;
              }

              if (matches[ln].index > lastPos) {
                emitRange(
                  nodes,
                  segments,
                  cursor,
                  lastPos,
                  matches[ln].index,
                  level,
                  state
                );
              }

              if (matches[ln].link) {
                const url = state.md.normalizeLink(matches[ln].replacement);
                if (htmlLinkLevel === 0 && state.md.validateLink(url)) {
                  token = new state.Token("link_open", "a", 1);
                  token.attrs = [["href", url]];
                  if (opts.discourse.previewing) {
                    token.attrs.push(["data-word", ""]);
                  }
                  token.level = level;
                  token.markup = "linkify";
                  token.info = "auto";
                  nodes.push(token);

                  emitRange(
                    nodes,
                    segments,
                    cursor,
                    matches[ln].index,
                    matches[ln].index + matches[ln].text.length,
                    level + 1,
                    state
                  );

                  token = new state.Token("link_close", "a", -1);
                  token.level = level;
                  token.markup = "linkify";
                  token.info = "auto";
                  nodes.push(token);
                } else {
                  emitRange(
                    nodes,
                    segments,
                    cursor,
                    matches[ln].index,
                    matches[ln].index + matches[ln].text.length,
                    level,
                    state
                  );
                }
              } else if (matches[ln].html) {
                token = new state.Token("html_inline", "", 0);
                token.content = matches[ln].replacement;
                token.level = level;
                nodes.push(token);
              } else {
                const emojiTokens =
                  md.options.discourse.features.emoji && matches[ln].replacement
                    ? applyEmojiToContent(matches[ln].replacement, state, {
                        applyOnlyEmoji: false,
                      })
                    : null;

                if (emojiTokens) {
                  for (const emojiToken of emojiTokens) {
                    emojiToken.level = level;
                    nodes.push(emojiToken);
                  }
                } else {
                  pushTextToken(nodes, matches[ln].replacement, level, state);
                }
              }

              lastPos = matches[ln].index + matches[ln].text.length;
            }

            if (lastPos < text.length) {
              emitRange(
                nodes,
                segments,
                cursor,
                lastPos,
                text.length,
                level,
                state
              );
            }

            if (md.options.discourse.features.emoji) {
              for (const node of nodes) {
                if (node.type === "emoji") {
                  stripOnlyEmojiClass(node);
                }
              }
              applyOnlyEmojiClassToTokens(nodes);
            }

            replacements.set(runStart, nodes);
            for (let k = runStart + 1; k <= runEnd; k++) {
              replacements.set(k, []);
            }
          }
        }

        state.tokens[j].children =
          md.options.discourse.helpers.applyReplacements(tokens, replacements);
      }
    };

    md.core.ruler.push("watched-words", applyWatchedWords);
  });
}
