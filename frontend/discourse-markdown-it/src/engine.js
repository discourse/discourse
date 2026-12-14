import markdownit from "markdown-it";
import AllowLister from "pretty-text/allow-lister";
import guid from "pretty-text/guid";
import { sanitize } from "pretty-text/sanitizer";
import { TextPostProcessRuler } from "./features/text-post-process.js";

const MAX_COOK_DEPTH = 4;
const MAX_REFERENCE_EXPANSION_MULTIPLIER = 10;
const MAX_REFERENCE_EXPANSION_MIN_LENGTH = 256_000;
const MAX_COOKED_OUTPUT_MULTIPLIER = 200;
const MAX_COOKED_OUTPUT_MIN_LENGTH = 2_000_000;
const MAX_COOKED_OUTPUT_MAX_LENGTH = 5_000_000;
const MAX_NESTED_COOK_OUTPUT_LENGTH = 512_000;

// note, this will mutate options due to the way the API is designed
// may need a refactor
export default function makeEngine(
  options,
  markdownItOptions,
  markdownItRules
) {
  const engine = makeMarkdownIt(markdownItOptions, markdownItRules);
  setupReferenceExpansionLimit(engine);
  setupRenderOutputLimit(engine);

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
  const cookState = (options.discourse.cookState ??= {
    depth: 0,
    nestedBudgetRemaining: null,
  });

  if (cookState.depth >= MAX_COOK_DEPTH) {
    if (options.discourse.strictOutputLimit) {
      throw new RangeError("Rendered markdown exceeds maximum output size");
    }
    return "";
  }

  const isRootCook = cookState.depth === 0;
  let localBudget;
  if (isRootCook) {
    localBudget = Math.min(
      Math.max(
        raw.length * MAX_COOKED_OUTPUT_MULTIPLIER,
        MAX_COOKED_OUTPUT_MIN_LENGTH
      ),
      MAX_COOKED_OUTPUT_MAX_LENGTH
    );
    cookState.nestedBudgetRemaining = Math.floor(localBudget / 2);
  } else {
    localBudget = Math.min(
      cookState.nestedBudgetRemaining ?? MAX_NESTED_COOK_OUTPUT_LENGTH,
      MAX_NESTED_COOK_OUTPUT_LENGTH
    );
    if (localBudget <= 0) {
      if (options.discourse.strictOutputLimit) {
        throw new RangeError("Rendered markdown exceeds maximum output size");
      }
      return "";
    }
  }

  const renderBudget = { remaining: localBudget, truncated: false };
  cookState.depth += 1;
  const prevHoisted = options.discourse.hoisted;
  const localHoisted = {};

  try {
    // we still have to hoist html_raw nodes so they bypass the allowlister
    // this is the case for oneboxes and also certain plugins that require
    // raw HTML rendering within markdown bbcode rules
    options.discourse.hoisted = localHoisted;

    let rendered = options.engine.render(raw, {
      __discourseRenderBudget: renderBudget,
    });
    let usedPlainTextFallback = false;
    if (renderBudget.truncated) {
      if (options.discourse.strictOutputLimit) {
        throw new RangeError("Rendered markdown exceeds maximum output size");
      }
      if (!isRootCook) {
        rendered = renderBoundedPlainText(raw, localBudget);
        renderBudget.remaining = 0;
        usedPlainTextFallback = true;
      }
    }
    let cooked = options.discourse.sanitizer(rendered).trim();

    if (!usedPlainTextFallback) {
      // opts.discourse.hoisted guid keys will be deleted within here to
      // keep the object empty
      cooked = unhoistForCooked(localHoisted, cooked);
    }

    if (!isRootCook && cookState.nestedBudgetRemaining !== null) {
      const consumed = localBudget - Math.max(renderBudget.remaining, 0);
      cookState.nestedBudgetRemaining = Math.max(
        cookState.nestedBudgetRemaining - consumed,
        0
      );
    }

    return cooked;
  } finally {
    options.discourse.hoisted = prevHoisted;
    cookState.depth -= 1;
    if (isRootCook) {
      cookState.nestedBudgetRemaining = null;
    }
  }
}

function renderBoundedPlainText(raw, maxLength) {
  const open = "<pre><code>";
  const close = "</code></pre>";
  const bodyBudget = maxLength - open.length - close.length;
  if (bodyBudget <= 0) {
    return "";
  }

  let result = "";
  for (const char of raw) {
    let escaped;
    switch (char) {
      case "&":
        escaped = "&amp;";
        break;
      case "<":
        escaped = "&lt;";
        break;
      case ">":
        escaped = "&gt;";
        break;
      case '"':
        escaped = "&quot;";
        break;
      case "'":
        escaped = "&#39;";
        break;
      default:
        escaped = char;
    }

    if (result.length + escaped.length > bodyBudget) {
      break;
    }
    result += escaped;
  }

  return `${open}${result}${close}`;
}

function wrapReferenceInlineRule(engine, ruleName, expectedTokenType) {
  const idx = engine.inline.ruler.__find__(ruleName);
  if (idx === -1) {
    return;
  }

  const rule = engine.inline.ruler.__rules__[idx];
  const origFn = rule.fn;
  engine.inline.ruler.at(
    ruleName,
    (state, silent) => {
      const refStack = state.env?.__discourseRefStack;
      if (!refStack) {
        return origFn(state, silent);
      }

      const frame = { silent, fromReference: false };
      refStack.push(frame);
      const tokenStart = state.tokens.length;
      try {
        const matched = origFn(state, silent);
        if (matched && !silent && frame.fromReference) {
          const token = state.tokens[tokenStart];
          if (token && token.type === expectedTokenType) {
            token.meta = { ...token.meta, fromReference: true };
          }
        }
        return matched;
      } finally {
        refStack.pop();
      }
    },
    { alt: rule.alt }
  );
}

function setupReferenceExpansionLimit(engine) {
  wrapReferenceInlineRule(engine, "link", "link_open");
  wrapReferenceInlineRule(engine, "image", "image");

  engine.core.ruler.before("inline", "discourse-reference-track", (state) => {
    if (!state.env?.__discourseRenderBudget) {
      return;
    }

    const refs = state.env?.references;
    if (!refs || typeof refs !== "object" || Object.keys(refs).length === 0) {
      return;
    }

    const refStack = [];
    state.env.__discourseRefStack = refStack;
    state.env.__discourseOrigReferences = refs;
    state.env.references = new Proxy(refs, {
      get(target, prop, receiver) {
        const value = Reflect.get(target, prop, receiver);
        if (
          Object.prototype.hasOwnProperty.call(target, prop) &&
          value &&
          refStack.length > 0
        ) {
          const top = refStack[refStack.length - 1];
          if (!top.silent) {
            top.fromReference = true;
          }
        }
        return value;
      },
    });
  });

  engine.core.ruler.after("inline", "discourse-reference-limit", (state) => {
    if (!state.env?.__discourseRenderBudget) {
      return;
    }

    if (state.env.__discourseOrigReferences) {
      state.env.references = state.env.__discourseOrigReferences;
      delete state.env.__discourseOrigReferences;
    }
    delete state.env.__discourseRefStack;

    const refs = state.env?.references;
    if (!refs || typeof refs !== "object" || Object.keys(refs).length === 0) {
      return;
    }

    const maxRefBytes = Math.max(
      state.src.length * MAX_REFERENCE_EXPANSION_MULTIPLIER,
      MAX_REFERENCE_EXPANSION_MIN_LENGTH
    );
    let expandedBytes = 0;

    function trimTokens(tokens) {
      const hiddenLinkStack = [];

      for (let i = 0; i < tokens.length; i++) {
        const token = tokens[i];

        if (token.type === "link_open") {
          let hidden = false;
          if (token.meta?.fromReference) {
            const href = token.attrGet("href") || "";
            const title = token.attrGet("title") || "";
            const size = href.length + title.length;
            if (expandedBytes + size > maxRefBytes) {
              token.attrs = [];
              token.hidden = true;
              hidden = true;
            } else {
              expandedBytes += size;
            }
          }
          hiddenLinkStack.push(hidden);
        } else if (token.type === "link_close") {
          if (hiddenLinkStack.pop()) {
            token.hidden = true;
          }
        } else if (token.type === "image") {
          if (token.meta?.fromReference) {
            const src = token.attrGet("src") || "";
            const title = token.attrGet("title") || "";
            const size = src.length + title.length;
            if (expandedBytes + size > maxRefBytes) {
              token.type = "text";
              token.tag = "";
              token.attrs = null;
              token.content = token.content || "";
              token.children = null;
            } else {
              expandedBytes += size;
            }
          }
        }

        if (token.children && token.children.length > 0) {
          trimTokens(token.children);
        }
      }
    }

    trimTokens(state.tokens);
  });
}

function setupRenderOutputLimit(engine) {
  const renderer = engine.renderer;

  function renderTokens(tokens, options, env, inline) {
    const renderBudget = env?.__discourseRenderBudget;
    if (!renderBudget || renderBudget.remaining === null) {
      return inline
        ? origRenderInline.call(this, tokens, options, env)
        : origRender.call(this, tokens, options, env);
    }

    let result = "";
    let skippedDepth = 0;
    const rules = this.rules;

    for (let i = 0, len = tokens.length; i < len; i++) {
      const token = tokens[i];
      const type = token.type;

      if (renderBudget.remaining <= 0) {
        if (token.nesting === 1) {
          renderBudget.truncated = true;
          skippedDepth += 1;
          continue;
        }
        if (token.nesting === -1) {
          if (skippedDepth > 0) {
            skippedDepth -= 1;
            continue;
          }
        } else {
          renderBudget.truncated = true;
          continue;
        }
      }

      let piece;
      if (!inline && type === "inline") {
        piece = this.renderInline(token.children, options, env);
      } else if (typeof rules[type] !== "undefined") {
        piece = rules[type](tokens, i, options, env, this);
      } else {
        piece = this.renderToken(tokens, i, options, env);
      }

      if (!inline && type === "inline") {
        result += piece;
        continue;
      }

      if (
        renderBudget.remaining <= 0 &&
        token.nesting !== -1 &&
        piece.length > 0
      ) {
        renderBudget.truncated = true;
        if (token.nesting === 1) {
          skippedDepth += 1;
        }
        continue;
      }

      if (piece.length > renderBudget.remaining && token.nesting !== -1) {
        renderBudget.remaining = 0;
        renderBudget.truncated = true;
        if (token.nesting === 1) {
          skippedDepth += 1;
        }
        continue;
      }

      renderBudget.remaining -= piece.length;
      result += piece;
    }

    return result;
  }

  const origRender = renderer.render;
  const origRenderInline = renderer.renderInline;

  renderer.render = function (tokens, options, env) {
    return renderTokens.call(this, tokens, options, env, false);
  };

  renderer.renderInline = function (tokens, options, env) {
    return renderTokens.call(this, tokens, options, env, true);
  };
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
  if (keys.length) {
    let found = true;

    // guids are hexadecimal digits and dashes, so they need no escaping here
    const keysRegExp = new RegExp(keys.join("|"), "g");

    const unhoist = function (key) {
      // A key is only safe to substitute where text may stand. The sanitizer
      // escapes "<" and ">" in attribute values, so anything between a "<" and
      // a ">" here is a tag, and raw HTML restored inside one would become
      // attributes the allow-lister never saw. Earlier substitutions move the
      // markup around the remaining keys, so where a key lands has to be
      // re-checked before every substitution rather than once for the pass.
      cooked = cooked.replace(/<[^>]*>/g, (tag) => tag.replace(keysRegExp, ""));

      cooked = cooked.replace(new RegExp(key, "g"), function () {
        found = true;
        return hoisted[key];
      });
      delete hoisted[key];
    };

    while (found) {
      found = false;
      keys.forEach(unhoist);
    }
  }

  return cooked;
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

// videoHTML and audioHTML follow the same HTML syntax
// as oneboxer.rb when dealing with these formats
function videoHTML(token) {
  const src = token.attrGet("src");
  const origSrc = token.attrGet("data-orig-src");
  const dataOrigSrcAttr = origSrc !== null ? `data-orig-src="${origSrc}"` : "";
  return `<div class="video-placeholder-container" data-video-src="${src}" ${dataOrigSrcAttr}>
  </div>`;
}

function audioHTML(token) {
  const src = token.attrGet("src");
  const origSrc = token.attrGet("data-orig-src");
  const dataOrigSrcAttr = origSrc !== null ? `data-orig-src="${origSrc}"` : "";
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

function renderImageOrPlayableMedia(tokens, idx, options, env, slf) {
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
  if (suffixes[0] === "video") {
    if (
      options.discourse.previewing &&
      !options.discourse.limitedSiteSettings.enableDiffhtmlPreview
    ) {
      const origSrc = token.attrGet("data-orig-src") || token.attrGet("src");
      const origSrcId = origSrc
        .substring(origSrc.lastIndexOf("/") + 1)
        .split(".")[0];
      return `<div class="onebox-placeholder-container" data-orig-src-id="${origSrcId}">
        <span class="placeholder-icon video"></span>
      </div>`;
    } else {
      return videoHTML(token);
    }
  } else if (suffixes[0] === "audio") {
    return audioHTML(token);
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
  engine.renderer.rules.image = renderImageOrPlayableMedia;
}

// discourse-encrypt wants this?
export const ATTACHMENT_CSS_CLASS = "attachment";

function renderAttachment(tokens, idx, options, env, slf) {
  const linkToken = tokens[idx];
  if (linkToken.hidden) {
    return "";
  }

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
