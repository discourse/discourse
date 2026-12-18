import markdownit from "markdown-it";
import AllowLister from "pretty-text/allow-lister";
import guid from "pretty-text/guid";
import { sanitize } from "pretty-text/sanitizer";
import { TextPostProcessRuler } from "./features/text-post-process.js";

// note, this will mutate options due to the way the API is designed
// may need a refactor
export default function makeEngine(
  options,
  markdownItOptions,
  markdownItRules
) {
  const engine = makeMarkdownIt(markdownItOptions, markdownItRules);

  const quotes =
    options.discourse.limitedSiteSettings.markdownTypographerQuotationMarks;

  if (quotes) {
    engine.options.quotes = quotes.split("|");
  }

  const tlds = options.discourse.limitedSiteSettings.markdownLinkifyTlds || "";
  engine.linkify.tlds(tlds.split("|"));
  engine.linkify.set({ fuzzyLink: true });

  setupUrlDecoding(engine);
  setupHoister(engine);
  setupImageAndPlayableMediaRenderer(engine);
  setupAttachments(engine);
  setupLiteralizeUploadLabels(engine);
  setupBlockBBCode(engine);
  setupInlineBBCode(engine);
  setupTextPostProcessRuler(engine);

  options.engine = engine;

  for (const [feature, callback] of options.pluginCallbacks) {
    if (options.discourse.features[feature]) {
      if (callback === null || callback === undefined) {
        // eslint-disable-next-line no-console
        console.log("BAD MARKDOWN CALLBACK FOUND");
        // eslint-disable-next-line no-console
        console.log(`FEATURE IS: ${feature}`);
      }
      engine.use(callback);
    }
  }

  setupLimitReferenceExpansion(engine);

  // top level markdown it notifier
  options.markdownIt = true;
  options.setup = true;

  if (!options.discourse.sanitizer || !options.sanitizer) {
    const allowLister = new AllowLister(options.discourse);

    options.allowListed.forEach(([feature, info]) => {
      allowLister.allowListFeature(feature, info);
    });

    options.allowLister = allowLister;
    // The identity sanitizer is for trusted input only. It also removes the
    // premise unhoistForCooked relies on, since nothing normalizes "<" and ">"
    // in attribute values any more.
    options.sanitizer = options.discourse.sanitizer = options.discourse.sanitize
      ? (a) => sanitize(a, allowLister)
      : (a) => a;
  }
}

export function cook(raw, options) {
  // we still have to hoist html_raw nodes so they bypass the allowlister
  // this is the case for oneboxes and also certain plugins that require
  // raw HTML rendering within markdown bbcode rules
  options.discourse.hoisted ??= {};

  const rendered = options.engine.render(raw);
  let cooked = options.discourse.sanitizer(rendered).trim();

  // opts.discourse.hoisted guid keys will be deleted within here to
  // keep the object empty
  cooked = unhoistForCooked(options.discourse.hoisted, cooked);

  return cooked;
}

function makeMarkdownIt(markdownItOptions, markdownItRules) {
  if (markdownItRules) {
    // Preset for "zero", https://github.com/markdown-it/markdown-it/blob/master/lib/presets/zero.js
    return markdownit("zero", markdownItOptions).enable(markdownItRules);
  } else {
    return markdownit(markdownItOptions);
  }
}

function setupUrlDecoding(engine) {
  // this fixed a subtle issue where %20 is decoded as space in
  // automatic urls
  engine.utils.lib.mdurl.decode.defaultChars = ";/?:@&=+$,# ";
}

// hoists html_raw tokens out of the render flow and replaces them
// with a GUID. this GUID is then replaced with the final raw HTML
// content in unhoistForCooked
function renderHoisted(tokens, idx, options) {
  const content = tokens[idx].content;
  if (content && content.length > 0) {
    let id = guid();
    options.discourse.hoisted[id] = content;
    return id;
  } else {
    return "";
  }
}

/**
 * Restores the raw HTML that `renderHoisted` set aside, putting each value back
 * where its placeholder stands in the sanitized output.
 *
 * Exported only so tests can pass a hoist map in directly. The placeholders are
 * minted while rendering, so a value holding another value's placeholder cannot
 * be produced through `cook`.
 *
 * @param {Record<string, string>} hoisted - Placeholders mapped to the raw HTML
 *   they stand for. Emptied as the keys are consumed.
 * @param {string} cooked - The sanitized output that holds the placeholders.
 * @returns {string} The output with every placeholder resolved or dropped.
 */
export function unhoistForCooked(hoisted, cooked) {
  const keys = Object.keys(hoisted);
  if (!keys.length) {
    return cooked;
  }

  // guids are hexadecimal digits and dashes, so they need no escaping here
  const keysRegExp = new RegExp(keys.join("|"), "g");

  // A key inside a tag is dropped, not substituted: the raw HTML would become
  // attributes the allow-lister never saw.
  const tagOrKeyRegExp = new RegExp(`<[^>]*>|${keys.join("|")}`, "g");

  const restore = (html) =>
    html.replace(tagOrKeyRegExp, (match) =>
      match.startsWith("<")
        ? match.replace(keysRegExp, "")
        : restore(hoisted[match])
    );

  const restored = restore(cooked);

  keys.forEach((key) => delete hoisted[key]);

  return restored;
}

// html_raw tokens, funnily enough, render raw HTML via renderHoisted and
// unhoistForCooked
function setupHoister(engine) {
  engine.renderer.rules.html_raw = renderHoisted;
}

// exported for test only
export function extractDataAttribute(str) {
  let sep = str.indexOf("=");
  if (sep === -1) {
    return null;
  }

  const key = `data-${str.slice(0, sep)}`.toLowerCase();
  if (!/^[A-Za-z]+[\w\-\:\.]*$/.test(key)) {
    return null;
  }

  const value = str.slice(sep + 1);
  return [key, value];
}

// Match the video and audio markup in oneboxer.rb.
function mediaHTML(token, type, escapeHtml) {
  const src = escapeHtml(token.attrGet("src"));
  const origSrc = token.attrGet("data-orig-src");
  const dataOrigSrcAttr =
    origSrc !== null ? `data-orig-src="${escapeHtml(origSrc)}"` : "";

  if (type === "video") {
    return `<div class="video-placeholder-container" data-video-src="${src}" ${dataOrigSrcAttr}>
  </div>`;
  }

  return `<audio preload="metadata" controls>
    <source src="${src}" ${dataOrigSrcAttr}>
    <a href="${src}">${src}</a>
  </audio>`;
}

// `[1-9][0-9]*` rather than `[1-9]+[0-9]*`: overlapping quantifiers force a
// rejected match to retry every split of a long digit run, which lets a small
// user-supplied suffix burn unbounded cooking time.
const IMG_SIZE_REGEX =
  /^([1-9][0-9]*)x([1-9][0-9]*)(\s*,\s*(x?)([1-9][0-9]{0,2})([%x]?))?$/;
function isKnownImageSuffix(segment) {
  return (
    segment === "video" ||
    segment === "audio" ||
    segment === "thumbnail" ||
    IMG_SIZE_REGEX.test(segment) ||
    !!extractDataAttribute(segment)
  );
}

function renderImageOrPlayableMedia(md, tokens, idx, options, env, slf) {
  const token = tokens[idx];
  const alt = slf.renderInlineAsText(token.children, options, env);
  const split = alt.split("|");

  // Find where structured suffixes begin by scanning from the right.
  // Everything before that boundary is alt text (which may contain pipes).
  let suffixStart = split.length;
  while (suffixStart > 1 && isKnownImageSuffix(split[suffixStart - 1])) {
    suffixStart--;
  }

  const altText = split.slice(0, suffixStart).join("|");
  const suffixes = split.slice(suffixStart);

  // markdown-it supports returning HTML instead of continuing to render the current token
  // see https://github.com/markdown-it/markdown-it/blob/master/docs/architecture.md#renderer
  // handles |video and |audio alt transformations for image tags
  const type = suffixes[0];
  if (type === "video" || type === "audio") {
    const { escapeHtml } = md.utils;
    if (
      type === "video" &&
      options.discourse.previewing &&
      !options.discourse.limitedSiteSettings.enableDiffhtmlPreview
    ) {
      const origSrc = token.attrGet("data-orig-src") || token.attrGet("src");
      const origSrcId = origSrc
        .substring(origSrc.lastIndexOf("/") + 1)
        .split(".")[0];
      return `<div class="onebox-placeholder-container" data-orig-src-id="${escapeHtml(origSrcId)}">
        <span class="placeholder-icon video"></span>
      </div>`;
    }

    return mediaHTML(token, type, escapeHtml);
  }

  // parsing ![myimage|500x300]() or ![myimage|75%]() or ![myimage|500x300, 75%]
  for (let i = 0, match, data; i < suffixes.length; ++i) {
    if ((match = suffixes[i].match(IMG_SIZE_REGEX)) && match[1] && match[2]) {
      let width = match[1];
      let height = match[2];

      // calculate using percentage
      if (match[5] && match[6] && match[6] === "%") {
        let percent = parseFloat(match[5]) / 100.0;
        width = parseInt(width * percent, 10);
        height = parseInt(height * percent, 10);
      }

      // calculate using only given width
      if (match[5] && match[6] && match[6] === "x") {
        let wr = parseFloat(match[5]) / width;
        width = parseInt(match[5], 10);
        height = parseInt(height * wr, 10);
      }

      // calculate using only given height
      if (match[5] && match[4] && match[4] === "x" && !match[6]) {
        let hr = parseFloat(match[5]) / height;
        height = parseInt(match[5], 10);
        width = parseInt(width * hr, 10);
      }

      if (token.attrIndex("width") === -1) {
        token.attrs.push(["width", width]);
      }

      if (token.attrIndex("height") === -1) {
        token.attrs.push(["height", height]);
      }

      if (
        options.discourse.previewing &&
        match[6] !== "x" &&
        match[4] !== "x"
      ) {
        token.attrs.push(["class", "resizable"]);
      }
    } else if ((data = extractDataAttribute(suffixes[i]))) {
      token.attrs.push(data);
    } else if (suffixes[i] === "thumbnail") {
      token.attrs.push(["data-thumbnail", "true"]);
    }
  }

  if (altText === "") {
    token.attrSet("role", "presentation");
  } else {
    token.attrSet("alt", altText);
  }

  return slf.renderToken(tokens, idx, options);
}

// we have taken over the ![]() syntax in markdown to
// be able to render a video or audio URL as well as the
// image using |video and |audio in the text inside []
function setupImageAndPlayableMediaRenderer(engine) {
  engine.renderer.rules.image = (...args) =>
    renderImageOrPlayableMedia(engine, ...args);
}

// discourse-encrypt wants this?
export const ATTACHMENT_CSS_CLASS = "attachment";

function renderAttachment(tokens, idx, options, env, slf) {
  const linkToken = tokens[idx];

  // Link text may span multiple tokens when it contains inline formatting.
  // Scan forward to find the last text token which holds the |attachment marker.
  let lastTextToken = null;
  for (let i = idx + 1; i < tokens.length; i++) {
    if (tokens[i].type === "link_close") {
      break;
    }
    if (tokens[i].type === "text" && tokens[i].content) {
      lastTextToken = tokens[i];
    }
  }

  if (lastTextToken) {
    const split = lastTextToken.content.split("|");
    const contentSplit = [];

    for (let i = 0, data; i < split.length; ++i) {
      if (split[i] === ATTACHMENT_CSS_CLASS) {
        linkToken.attrs.unshift(["class", split[i]]);
      } else if ((data = extractDataAttribute(split[i]))) {
        linkToken.attrs.push(data);
      } else {
        contentSplit.push(split[i]);
      }
    }

    if (contentSplit.length > 0) {
      lastTextToken.content = contentSplit.join("|");
    }
  }

  return slf.renderToken(tokens, idx, options);
}

function setupAttachments(engine) {
  engine.renderer.rules.link_open = renderAttachment;
}

// Rebuilds a label's source text from the parsed inline tokens, treating
// emphasis/strikethrough delimiters as literal characters (using each token's
// `markup` field). Used to reverse inline parsing on labels we want to keep
// verbatim.
const EMPHASIS_MARKUP = /^[_*~]+$/;
function reconstructLiteralLabel(tokens) {
  let result = "";
  for (const token of tokens) {
    if (token.type === "text" || token.type === "text_special") {
      result += token.content;
    } else if (token.type === "code_inline") {
      const markup = token.markup || "`";
      result += `${markup}${token.content}${markup}`;
    } else if (token.type.endsWith("_open") || token.type.endsWith("_close")) {
      // `markup` is only reliable as source text for emphasis/strong/strike
      // delimiters. Other open/close tokens (linkify, autolink) store a
      // descriptor like "linkify" — skip those.
      const markup = token.markup || "";
      if (EMPHASIS_MARKUP.test(markup)) {
        result += markup;
      }
    } else if (token.type === "softbreak" || token.type === "hardbreak") {
      result += " ";
    } else if (token.children) {
      result += reconstructLiteralLabel(token.children);
    }
  }
  return result;
}

// Discourse generates upload markdown like `![name|100x100](upload://hash)`
// and `[name|attachment](upload://hash)`. By default markdown-it runs inline
// parsing on the label, which italicizes filenames containing `_`, strips
// them from the alt attribute, and can hide the `|attachment` marker behind
// formatting tokens.
//
// This core ruler walks the parsed tokens, finds links/images whose URL is
// an `upload://` short URL, and collapses their children back to a single
// literal text token. Emphasis and other inline formatting are preserved as
// literal characters so the rendered output matches the original filename.
function literalizeUploadLabels(state) {
  for (const block of state.tokens) {
    const children = block.children;
    if (!children) {
      continue;
    }

    for (let i = 0; i < children.length; i++) {
      const token = children[i];

      if (token.type === "image") {
        if (token.attrGet("src")?.startsWith("upload://")) {
          const literal = reconstructLiteralLabel(token.children);
          const text = new state.Token("text", "", 0);
          text.content = literal;
          token.children = [text];
          token.content = literal;
        }
      } else if (
        token.type === "link_open" &&
        token.attrGet("href")?.startsWith("upload://")
      ) {
        // Markdown can't nest links, so the first `link_close` is ours.
        let j = i + 1;
        while (j < children.length && children[j].type !== "link_close") {
          j++;
        }
        if (j > i + 1) {
          const literal = reconstructLiteralLabel(children.slice(i + 1, j));
          const text = new state.Token("text", "", 0);
          text.content = literal;
          children.splice(i + 1, j - i - 1, text);
        }
      }
    }
  }
}

function setupLiteralizeUploadLabels(engine) {
  engine.core.ruler.push("literalize_upload_labels", literalizeUploadLabels);
}

const REFERENCE_EXPANSION_BUDGET_CHARS = 100_000;

function referenceAttributeLength(token) {
  let length = 0;
  if (token.attrs) {
    for (const [, value] of token.attrs) {
      length += value?.length ?? 0;
    }
  }
  return length;
}

function collapsedReferenceTextToken(state, content, level = 0) {
  const token = new state.Token("reference_expansion_text", "", 0);
  token.content = content;
  token.level = level;
  return token;
}

function appendCollapsedImageChildren(result, state, children, level) {
  for (const child of children) {
    if (
      child.type === "text" ||
      child.type === "code_inline" ||
      child.type === "html_inline" ||
      child.type === "text_special"
    ) {
      if (child.content) {
        result.push(collapsedReferenceTextToken(state, child.content, level));
      }
    } else if (child.type === "softbreak" || child.type === "hardbreak") {
      result.push(collapsedReferenceTextToken(state, "\n", level));
    } else if (child.type === "image" && child.children) {
      appendCollapsedImageChildren(result, state, child.children, level);
    }
  }
}

function isReferenceExpandedToken(token) {
  return Boolean(token.meta?.label || token.meta?.referenceDerived);
}

function findMatchingLinkClose(tokens, openIndex) {
  let depth = 1;
  for (let i = openIndex + 1; i < tokens.length; i++) {
    if (tokens[i].type === "link_open") {
      depth++;
    } else if (tokens[i].type === "link_close") {
      depth--;
      if (depth === 0) {
        return i;
      }
    }
  }
  return -1;
}

function referenceExpansionCost(token, references) {
  const ref =
    token.meta?.label && Object.hasOwn(references, token.meta.label)
      ? references[token.meta.label]
      : null;

  if (ref) {
    if (token.meta?.referenceDerived) {
      return ref.href?.length ?? 0;
    }
    return (ref.href?.length ?? 0) + (ref.title?.length ?? 0);
  }

  return referenceAttributeLength(token);
}

function preservesReferenceHref(token, state) {
  const label = token.meta?.label;
  const references = state.env.references;
  if (!label || !Object.hasOwn(references, label)) {
    return false;
  }

  if (!token.meta?.referenceDerived) {
    return true;
  }

  const dest = token.attrGet(token.type === "image" ? "src" : "href");
  return (
    dest === references[label].href ||
    dest === state.md.normalizeLink(references[label].href)
  );
}

function limitReferenceExpansionInTokens(tokens, state, budgetState) {
  let result = null;

  for (let i = 0; i < tokens.length; i++) {
    const token = tokens[i];

    if (
      (token.type === "link_open" || token.type === "image") &&
      isReferenceExpandedToken(token)
    ) {
      const label = token.meta?.label;
      const cost = referenceExpansionCost(token, state.env.references);
      if (
        label &&
        !budgetState.seenLabels.has(label) &&
        preservesReferenceHref(token, state)
      ) {
        budgetState.seenLabels.add(label);
        budgetState.remaining = Math.max(0, budgetState.remaining - cost);
      } else if (cost > budgetState.remaining) {
        if (token.type === "image") {
          if (!result) {
            result = tokens.slice(0, i);
          }
          result.push(collapsedReferenceTextToken(state, "![", token.level));
          if (token.children?.length) {
            appendCollapsedImageChildren(
              result,
              state,
              token.children,
              token.level
            );
          } else if (token.content) {
            result.push(
              collapsedReferenceTextToken(state, token.content, token.level)
            );
          }
          result.push(collapsedReferenceTextToken(state, "]", token.level));
          continue;
        } else {
          const closeIndex = findMatchingLinkClose(tokens, i);
          tokens[i] = collapsedReferenceTextToken(state, "[", token.level);
          if (closeIndex !== -1) {
            let nestedLinkDepth = 0;
            for (let j = i + 1; j < closeIndex; j++) {
              if (tokens[j].type === "link_open") {
                nestedLinkDepth++;
              } else if (tokens[j].type === "link_close") {
                nestedLinkDepth--;
              } else if (nestedLinkDepth === 0 && tokens[j].type === "text") {
                tokens[j].type = "reference_expansion_text";
              }
            }
            tokens[closeIndex] = collapsedReferenceTextToken(
              state,
              "]",
              tokens[closeIndex].level
            );
          }
          if (result) {
            result.push(tokens[i]);
          }
          continue;
        }
      } else {
        budgetState.remaining -= cost;
      }
    }

    if (token.children && token.type !== "image") {
      token.children = limitReferenceExpansionInTokens(
        token.children,
        state,
        budgetState
      );
    }

    if (result) {
      result.push(token);
    }
  }

  return result ?? tokens;
}

function limitReferenceExpansion(state) {
  if (!state.env?.references) {
    return;
  }

  const budgetState = {
    remaining: Math.max(state.src.length, REFERENCE_EXPANSION_BUDGET_CHARS),
    seenLabels: new Set(),
  };

  state.tokens = limitReferenceExpansionInTokens(
    state.tokens,
    state,
    budgetState
  );
}

function setupLimitReferenceExpansion(engine) {
  engine.renderer.rules.reference_expansion_text = (tokens, idx) =>
    engine.utils.escapeHtml(tokens[idx].content);
  try {
    engine.core.ruler.before(
      "upload-protocol",
      "limit_reference_expansion",
      limitReferenceExpansion
    );
  } catch {
    engine.core.ruler.after(
      "literalize_upload_labels",
      "limit_reference_expansion",
      limitReferenceExpansion
    );
  }
}

// TODO we may just use a proper ruler from markdown it... this is a basic proxy
class Ruler {
  constructor() {
    this.rules = [];
  }

  getRules() {
    return this.rules;
  }

  getRuleForTag(tag) {
    this.ensureCache();
    if (this.cache.hasOwnProperty(tag)) {
      return this.cache[tag];
    }
  }

  ensureCache() {
    if (this.cache) {
      return;
    }

    this.cache = {};
    for (let i = this.rules.length - 1; i >= 0; i--) {
      let info = this.rules[i];
      this.cache[info.rule.tag] = info;
    }
  }

  push(name, rule) {
    this.rules.push({ name, rule });
    this.cache = null;
  }
}

// block bb code ruler for parsing of quotes / code / polls
function setupBlockBBCode(engine) {
  engine.block.bbcode = { ruler: new Ruler() };
}

// inline bbcode ruler for parsing of spoiler tags, discourse-chart etc
function setupInlineBBCode(engine) {
  engine.inline.bbcode = { ruler: new Ruler() };
}

// rule for text replacement via regex, used for @mentions, category hashtags, etc.
function setupTextPostProcessRuler(engine) {
  engine.core.textPostProcess = { ruler: new TextPostProcessRuler() };
}
