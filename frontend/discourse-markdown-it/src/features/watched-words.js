import { overlapsRange } from "../watched-word-replacer.js";

const MAX_MATCHES = 100;

function isLinkOpen(str) {
  return /^<a[>\s]/i.test(str);
}

function isLinkClose(str) {
  return /^<\/a\s*>/i.test(str);
}

function findAllMatches(text, matchers) {
  const matches = [];

  for (const { pattern, replacement, link, html } of matchers) {
    if (matches.length >= MAX_MATCHES) {
      break;
    }

    for (const match of text.matchAll(pattern)) {
      const span = match.indices?.[1];
      if (match[1] === undefined || !span) {
        continue;
      }

      matches.push({
        index: span[0],
        text: match[1],
        replacement,
        link,
        html,
      });

      if (matches.length >= MAX_MATCHES) {
        break;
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
const HASHTAG_ICON_SPAN = 4;

export function setup(helper) {
  const opts = helper.getOptions();

  helper.registerPlugin((md) => {
    const matchers = [];

    if (md.options.discourse.watchedWordsReplace) {
      Object.entries(md.options.discourse.watchedWordsReplace).forEach(
        ([regexpString, options]) => {
          matchers.push({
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
            pattern: new RegExp(
              regexpString,
              options.case_sensitive ? "gud" : "guid"
            ),
            replacement: options.replacement,
            link: true,
          });
        }
      );
    }

    if (matchers.length === 0) {
      return;
    }

    const cache = new Map();

    md.core.ruler.push("watched-words", (state) => {
      for (let j = 0, l = state.tokens.length; j < l; j++) {
        if (state.tokens[j].type !== "inline") {
          continue;
        }

        let tokens = state.tokens[j].children;

        let markdownLinkLevel = 0;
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

        let replacements = null;

        // We scan from the end, to keep position when new tags added.
        // Use reversed logic in links start/end match
        for (let i = tokens.length - 1; i >= 0; i--) {
          const currentToken = tokens[i];

          // Skip content of markdown links
          if (currentToken.type === "link_close") {
            markdownLinkLevel++;
            continue;
          }

          if (currentToken.type === "link_open") {
            if (markdownLinkLevel > 0) {
              markdownLinkLevel--;
            }
            continue;
          }

          if (markdownLinkLevel > 0) {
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

          if (currentToken.type === "text") {
            const text = currentToken.content;
            const replacedRanges = currentToken._replacedRanges;
            if (replacedRanges) {
              delete currentToken._replacedRanges;
            }

            let matches;
            if (cache.has(text)) {
              matches = cache.get(text);
            } else {
              matches = findAllMatches(text, matchers);
              cache.set(text, matches);
            }

            if (matches.length === 0) {
              continue;
            }

            // Now split string to nodes
            const nodes = [];
            let level = currentToken.level;
            let lastPos = 0;
            let applied = false;

            let token;
            for (let ln = 0; ln < matches.length; ln++) {
              if (
                !matches[ln].link &&
                replacedRanges &&
                overlapsRange(
                  replacedRanges,
                  matches[ln].index,
                  matches[ln].index + matches[ln].text.length,
                  true
                )
              ) {
                continue;
              }

              let linkUrl = null;
              if (matches[ln].link) {
                if (htmlLinkLevel > 0) {
                  continue;
                }
                linkUrl = state.md.normalizeLink(matches[ln].replacement);
                if (!state.md.validateLink(linkUrl)) {
                  continue;
                }
              }

              if (matches[ln].index < lastPos) {
                continue;
              }

              applied = true;

              if (matches[ln].index > lastPos) {
                token = new state.Token("text", "", 0);
                token.content = text.slice(lastPos, matches[ln].index);
                token.level = level;
                nodes.push(token);
              }

              if (matches[ln].link) {
                token = new state.Token("link_open", "a", 1);
                token.attrs = [["href", linkUrl]];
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
                let tokenType = matches[ln].html ? "html_inline" : "text";
                token = new state.Token(tokenType, "", 0);
                token.content = matches[ln].replacement;
                token.level = level;
                nodes.push(token);
              }

              lastPos = matches[ln].index + matches[ln].text.length;
            }

            if (!applied) {
              continue;
            }

            if (lastPos < text.length) {
              token = new state.Token("text", "", 0);
              token.content = text.slice(lastPos);
              token.level = level;
              nodes.push(token);
            }

            replacements ||= new Map();
            replacements.set(i, nodes);
          }
        }

        if (replacements) {
          state.tokens[j].children =
            md.options.discourse.helpers.applyReplacements(
              tokens,
              replacements
            );
        }
      }
    });
  });
}
