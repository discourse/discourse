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

function compareMatches(a, b) {
  return (
    a.index - b.index ||
    a.matcherIndex - b.matcherIndex ||
    b.text.length - a.text.length
  );
}

function collectMatches(text, matchers, matches, limit) {
  let added = 0;

  for (const {
    word,
    pattern,
    replacement,
    link,
    html,
    matcherIndex,
  } of matchers) {
    if (added >= limit) {
      break;
    }

    if (word.test(text)) {
      for (const match of text.matchAll(pattern)) {
        const index = match.index + match[0].indexOf(match[1]);

        matches.push({
          index,
          text: match[1],
          replacement,
          link,
          html,
          matcherIndex,
        });
        added++;

        if (added >= limit) {
          break;
        }
      }
    }
  }
}

function nextEmojiCoveringMatch(iterator, matcher, emojiSpans, minIndex) {
  for (let step = iterator.next(); !step.done; step = iterator.next()) {
    const match = step.value;
    const index = match.index + match[0].indexOf(match[1]);
    if (index < minIndex) {
      continue;
    }

    const end = index + match[1].length;
    if (!coversWholeEmojiSpan(index, end, emojiSpans)) {
      continue;
    }

    return {
      index,
      text: match[1],
      replacement: matcher.replacement,
      link: matcher.link,
      html: matcher.html,
      matcherIndex: matcher.matcherIndex,
    };
  }

  return null;
}

function findSegmentMatches(text, replaceMatchers, linkMatchers, cache) {
  if (cache.has(text)) {
    return cache.get(text);
  }

  const matches = [];
  if (replaceMatchers.length > 0) {
    collectMatches(text, replaceMatchers, matches, MAX_MATCHES);
  }
  if (linkMatchers.length > 0) {
    collectMatches(text, linkMatchers, matches, MAX_MATCHES);
  }

  matches.sort(compareMatches);
  cache.set(text, matches);
  return matches;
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

  const streams = [];
  for (const matcher of replaceMatchers) {
    if (!matcher.word.test(text)) {
      continue;
    }

    const iterator = text.matchAll(matcher.pattern);
    const first = nextEmojiCoveringMatch(iterator, matcher, emojiSpans, 0);
    if (first) {
      streams.push({
        current: first,
        advance(minIndex) {
          this.current = nextEmojiCoveringMatch(
            iterator,
            matcher,
            emojiSpans,
            minIndex
          );
        },
      });
    }
  }

  if (streams.length === 0) {
    return segmentMatches;
  }

  if (segmentMatches.length > 0) {
    let segIdx = 0;
    streams.push({
      current: segmentMatches[0],
      advance(minIndex) {
        segIdx++;
        while (
          segIdx < segmentMatches.length &&
          segmentMatches[segIdx].index < minIndex
        ) {
          segIdx++;
        }
        this.current =
          segIdx < segmentMatches.length ? segmentMatches[segIdx] : null;
      },
    });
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

    streams[bestIdx].advance(lastPos);
    for (let i = streams.length - 1; i >= 0; i--) {
      if (i !== bestIdx && streams[i].current.index < lastPos) {
        streams[i].advance(lastPos);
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
