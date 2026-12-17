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

function coversWholeEmojiSpan(matchStart, matchEnd, emojiSpans) {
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
    return false;
  }

  if (emojiSpans[lo].start < matchStart || emojiSpans[lo].end > matchEnd) {
    return false;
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

  return emojiSpans[lastLo].end <= matchEnd;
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

function compareMatches(a, b) {
  return (
    a.index - b.index ||
    a.matcherIndex - b.matcherIndex ||
    b.text.length - a.text.length
  );
}

function nextPatternMatch(text, matcher, searchPos, minIndex, emojiSpans) {
  const pattern = matcher.pattern;
  pattern.lastIndex = searchPos;

  let match;
  while ((match = pattern.exec(text)) !== null) {
    const index = match.index + match[0].indexOf(match[1]);
    const end = index + match[1].length;

    if (match[0].length === 0) {
      pattern.lastIndex = advanceCodePoint(text, match.index);
    }

    if (index < minIndex) {
      if (end > minIndex) {
        const prevBoundary = stepBackCodePoint(text, minIndex);
        const rewind = match.index < prevBoundary ? prevBoundary : minIndex;
        if (rewind > match.index) {
          pattern.lastIndex = rewind;
        }
      }
      continue;
    }

    if (emojiSpans && !coversWholeEmojiSpan(index, end, emojiSpans)) {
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
      },
      nextSearchPos: pattern.lastIndex,
    };
  }

  return null;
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
    advance(nextMinIndex, isWinner) {
      const searchPos = isWinner
        ? this.nextSearchPos
        : stepBackCodePoint(text, nextMinIndex);
      const next = nextPatternMatch(
        text,
        matcher,
        searchPos,
        nextMinIndex,
        emojiSpans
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
  minIndex = 0
) {
  if (minIndex === 0 && cache.has(text)) {
    return cache.get(text);
  }

  const streams = [];
  for (const matcher of replaceMatchers) {
    const stream = createMatcherStream(text, matcher, minIndex, null);
    if (stream) {
      streams.push(stream);
    }
  }
  for (const matcher of linkMatchers) {
    const stream = createMatcherStream(text, matcher, minIndex, null);
    if (stream) {
      streams.push(stream);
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
      ? linkCount >= MAX_MATCHES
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

  if (minIndex === 0) {
    cache.set(text, matches);
  }
  return matches;
}

function createSegmentStream(segments, replaceMatchers, linkMatchers, cache) {
  let segIndex = -1;
  let queue = [];
  let queueIdx = 0;
  let activeSeg = null;

  const loadSegment = (idx, minLocalIndex) => {
    const seg = segments[idx];
    const segMatches = findSegmentMatches(
      seg.token.content,
      replaceMatchers,
      linkMatchers,
      cache,
      minLocalIndex
    );

    activeSeg = seg;
    queue = segMatches.map((m) => ({
      index: seg.start + m.index,
      text: m.text,
      replacement: m.replacement,
      link: m.link,
      html: m.html,
      matcherIndex: m.matcherIndex,
    }));
    queueIdx = 0;
  };

  const pullNext = (minIndex, isWinner) => {
    if (
      !isWinner &&
      activeSeg &&
      activeSeg.start < minIndex &&
      minIndex < activeSeg.end
    ) {
      loadSegment(segIndex, minIndex - activeSeg.start);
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
      loadSegment(segIndex, minLocalIndex);
    }
  };

  const first = pullNext(0, true);
  if (!first) {
    return null;
  }

  return {
    current: first,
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
  cache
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

  if (streams.length === 0) {
    const segmentMatches = [];
    for (const seg of segments) {
      if (seg.isEmoji) {
        continue;
      }

      const segMatches = findSegmentMatches(
        seg.token.content,
        replaceMatchers,
        linkMatchers,
        cache
      );

      for (const segMatch of segMatches) {
        segmentMatches.push({
          index: seg.start + segMatch.index,
          text: segMatch.text,
          replacement: segMatch.replacement,
          link: segMatch.link,
          html: segMatch.html,
          matcherIndex: segMatch.matcherIndex,
        });
      }
    }

    return segmentMatches;
  }

  const segmentStream = createSegmentStream(
    segments,
    replaceMatchers,
    linkMatchers,
    cache
  );
  if (segmentStream) {
    streams.push(segmentStream);
  }

  const matches = [];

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

            const matches = findAllMatches(
              text,
              segments,
              replaceMatchers,
              linkMatchers,
              emojiSpans,
              cache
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
