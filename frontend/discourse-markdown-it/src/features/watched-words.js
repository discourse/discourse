import {
  applyEmojiToContent,
  applyOnlyEmojiClassToTokens,
  stripOnlyEmojiClass,
} from "./emoji.js";

const MAX_MATCHES = 100;

function isLinkOpen(str) {
  return /^<a[>\s]/i.test(str);
}

function isLinkClose(str) {
  return /^<\/a\s*>/i.test(str);
}

function pushTextToken(nodes, content, level, state) {
  if (!content) {
    return;
  }

  const prev = nodes[nodes.length - 1];
  if (prev && prev.type === "text" && prev.level === level) {
    prev.content += content;
    return;
  }

  const token = new state.Token("text", "", 0);
  token.content = content;
  token.level = level;
  nodes.push(token);
}

function recomputeOnlyEmoji(tokens, start, end) {
  const segment = tokens.slice(start, end);
  for (const token of segment) {
    if (token.type === "emoji") {
      stripOnlyEmojiClass(token);
    }
  }
  applyOnlyEmojiClassToTokens(segment);
}

function applyTokenReplacements(tokens, replacements) {
  if (replacements.size === 0) {
    return tokens;
  }

  const rebuilt = [];
  for (let i = 0; i < tokens.length; i++) {
    const replacement = replacements.get(i);
    if (replacement) {
      for (let j = 0; j < replacement.length; j++) {
        rebuilt.push(replacement[j]);
      }
    } else {
      rebuilt.push(tokens[i]);
    }
  }

  return rebuilt;
}

function updateOnlyEmojiForModifiedSegments(
  originalTokens,
  newTokens,
  replacements
) {
  let newIndex = 0;
  let segStart = -1;
  let segModified = false;

  for (let i = 0; i < originalTokens.length; i++) {
    const isReplaced = replacements.has(i);
    const count = isReplaced ? replacements.get(i).length : 1;

    if (isReplaced && count === 0) {
      segModified = true;
      continue;
    }

    for (let k = 0; k < count; k++) {
      const token = newTokens[newIndex];
      if (token.type === "text" || token.type === "emoji") {
        if (segStart === -1) {
          segStart = newIndex;
        }
        if (isReplaced) {
          segModified = true;
        }
      } else {
        if (segStart !== -1 && segModified) {
          recomputeOnlyEmoji(newTokens, segStart, newIndex);
        }
        segStart = -1;
        segModified = false;
      }
      newIndex++;
    }
  }

  if (segStart !== -1 && segModified) {
    recomputeOnlyEmoji(newTokens, segStart, newIndex);
  }
}

function findAllMatches(text, matchers, allowLinks) {
  const matches = [];

  for (const { word, pattern, replacement, link, html } of matchers) {
    if (link && !allowLinks) {
      continue;
    }

    if (matches.length >= MAX_MATCHES) {
      break;
    }

    if (!word || word.test(text)) {
      for (const match of text.matchAll(pattern)) {
        const hasCaptureGroup = match[1] !== undefined;
        matches.push({
          index: hasCaptureGroup ? match.indices[1][0] : match.index,
          text: hasCaptureGroup ? match[1] : match[0],
          replacement,
          link,
          html,
        });

        if (matches.length >= MAX_MATCHES) {
          break;
        }
      }
    }
  }

  return matches.sort((a, b) => a.index - b.index);
}

// We need this to load after mentions and hashtags which are priority 0
export const priority = 1;

const NONE = 0;
const MENTION = 1;
const HASHTAG_LINK = 2;
const HASHTAG_SPAN = 3;

export function setup(helper) {
  const opts = helper.getOptions();

  helper.registerPlugin((md) => {
    const matchers = [];

    if (md.options.discourse.watchedWordsReplace) {
      Object.entries(md.options.discourse.watchedWordsReplace).forEach(
        ([regexpString, options]) => {
          matchers.push({
            word: options.regexp
              ? new RegExp(options.regexp, options.case_sensitive ? "u" : "ui")
              : null,
            pattern: new RegExp(
              regexpString,
              options.case_sensitive ? "gud" : "guid"
            ),
            replacement: options.replacement ?? "",
            link: false,
            html: options.html,
          });
        }
      );
    }

    if (md.options.discourse.watchedWordsLink) {
      Object.entries(md.options.discourse.watchedWordsLink).forEach(
        ([regexpString, options]) => {
          matchers.push({
            word: options.regexp
              ? new RegExp(options.regexp, options.case_sensitive ? "u" : "ui")
              : null,
            pattern: new RegExp(
              regexpString,
              options.case_sensitive ? "gud" : "guid"
            ),
            replacement: options.replacement ?? "",
            link: true,
          });
        }
      );
    }

    if (matchers.length === 0) {
      return;
    }

    md.core.ruler.push("watched-words", (state) => {
      const cache = new Map();
      const noLinkCache = new Map();

      for (let j = 0, l = state.tokens.length; j < l; j++) {
        if (state.tokens[j].type !== "inline") {
          continue;
        }

        const tokens = state.tokens[j].children;
        const replacements = new Map();

        let htmlLinkLevel = 0;

        // We scan once to mark tokens that must be skipped because they are
        // mentions or hashtags
        let lastType = NONE;
        let hashtagSpanDepth = 0;
        for (let i = 0; i < tokens.length; ++i) {
          const currentToken = tokens[i];

          if (lastType === NONE) {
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
              if (currentToken.type === "link_open") {
                lastType = HASHTAG_LINK;
              } else {
                lastType = HASHTAG_SPAN;
                hashtagSpanDepth = 1;
              }
            }
          } else if (
            lastType === HASHTAG_SPAN &&
            currentToken.type === "span_open"
          ) {
            hashtagSpanDepth++;
          }

          if (lastType !== NONE) {
            currentToken.skipReplace = true;
          }

          if (
            (lastType === MENTION && currentToken.type === "mention_close") ||
            (lastType === HASHTAG_LINK && currentToken.type === "link_close")
          ) {
            lastType = NONE;
          } else if (
            lastType === HASHTAG_SPAN &&
            currentToken.type === "span_close"
          ) {
            hashtagSpanDepth--;
            if (hashtagSpanDepth === 0) {
              lastType = NONE;
            }
          }
        }

        for (let i = 0; i < tokens.length; i++) {
          const currentToken = tokens[i];

          // Skip content of markdown links
          if (currentToken.type === "link_open") {
            const linkLevel = currentToken.level;
            i++;
            while (
              i < tokens.length &&
              !(
                tokens[i].type === "link_close" && tokens[i].level === linkLevel
              )
            ) {
              i++;
            }
            continue;
          }

          // Skip content of html tag links
          if (currentToken.type === "html_inline") {
            if (isLinkOpen(currentToken.content)) {
              htmlLinkLevel++;
            } else if (isLinkClose(currentToken.content) && htmlLinkLevel > 0) {
              htmlLinkLevel--;
            }
          }

          // Skip content of mentions or hashtags
          if (currentToken.skipReplace) {
            continue;
          }

          if (currentToken.type === "text") {
            const text = currentToken.content;
            const allowLinks = htmlLinkLevel === 0;
            const matchCache = allowLinks ? cache : noLinkCache;

            let matches;
            if (matchCache.has(text)) {
              matches = matchCache.get(text);
            } else {
              matches = findAllMatches(text, matchers, allowLinks);
              matchCache.set(text, matches);
            }

            if (matches.length === 0) {
              continue;
            }

            // Now split string to nodes
            const nodes = [];
            let level = currentToken.level;
            let lastPos = 0;

            let token;
            for (let ln = 0; ln < matches.length; ln++) {
              if (matches[ln].index < lastPos) {
                continue;
              }

              if (matches[ln].index > lastPos) {
                pushTextToken(
                  nodes,
                  text.slice(lastPos, matches[ln].index),
                  level,
                  state
                );
              }

              if (matches[ln].link) {
                const url = state.md.normalizeLink(matches[ln].replacement);
                if (allowLinks && state.md.validateLink(url)) {
                  token = new state.Token("link_open", "a", 1);
                  token.attrs = [["href", url]];
                  if (opts.discourse.previewing) {
                    token.attrs.push(["data-word", ""]);
                  }
                  token.level = level++;
                  token.markup = "linkify";
                  token.info = "auto";
                  nodes.push(token);

                  token = new state.Token("text", "", 0);
                  token.content = matches[ln].text;
                  token.level = level;
                  nodes.push(token);

                  token = new state.Token("link_close", "a", -1);
                  token.level = --level;
                  token.markup = "linkify";
                  token.info = "auto";
                  nodes.push(token);
                } else {
                  pushTextToken(nodes, matches[ln].text, level, state);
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
                    if (emojiToken.type === "text") {
                      pushTextToken(nodes, emojiToken.content, level, state);
                    } else {
                      nodes.push(emojiToken);
                    }
                  }
                } else {
                  pushTextToken(nodes, matches[ln].replacement, level, state);
                }
              }

              lastPos = matches[ln].index + matches[ln].text.length;
            }

            if (lastPos < text.length) {
              pushTextToken(nodes, text.slice(lastPos), level, state);
            }

            replacements.set(i, nodes);
          }
        }

        if (replacements.size > 0) {
          const applyReplacements =
            md.options.discourse.helpers.applyReplacements ??
            applyTokenReplacements;
          const newTokens = applyReplacements(tokens, replacements);
          state.tokens[j].children = newTokens;

          if (md.options.discourse.features.emoji) {
            updateOnlyEmojiForModifiedSegments(tokens, newTokens, replacements);
          }
        }
      }
    });
  });
}
