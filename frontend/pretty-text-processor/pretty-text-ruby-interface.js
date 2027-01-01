import AllowLister from "pretty-text/allow-lister";
import {
  emojiReplacementRegex,
  performEmojiEscape,
  performEmojiUnescape,
} from "pretty-text/emoji";
import { sanitize as sanitizeHtml } from "pretty-text/sanitizer";
import * as avatarUtils from "discourse/lib/avatar-utils";
import loadPluginFeatures from "discourse/static/markdown-it/features";
import DiscourseMarkdownIt from "discourse-markdown-it";
import {
  markBBCodeTags,
  rewriteBBCodeTag,
  scanBBCodeTags,
} from "discourse-markdown-it/bbcode-rewriter";
import { resetTranslationTree } from "discourse-markdown-it/features/emoji";
import {
  scanHashtags,
  spliceHashtags,
} from "discourse-markdown-it/features/hashtag-autocomplete";
import { runtime } from "./runtime-state.js";

// Passed to the markdown pipeline as plain callbacks, so functions not methods.
const ruby = globalThis.__Ruby;

function getURLNoCDN(url) {
  const paths = runtime.paths;
  if (!url) {
    return url;
  }
  if (url !== "/" && !/^\/[^\/]/.test(url)) {
    return url;
  }
  if (url.startsWith(`${paths.baseUri}/`) || url === paths.baseUri) {
    return url;
  }
  if (url[0] !== "/") {
    url = "/" + url;
  }
  return paths.baseUri + url;
}

function getURL(url) {
  const paths = runtime.paths;
  url = getURLNoCDN(url);
  if (paths.CDN && /^\\\/[^\\\/]/.test(url)) {
    url = paths.CDN + url;
  } else if (paths.S3CDN) {
    url = url.replace(paths.S3BaseUrl, paths.S3CDN);
  }
  return url;
}

const lookupUploadUrls = (urls) => ruby.lookup_upload_urls(urls);
const getTopicInfo = (i) => ruby.get_topic_info(i);
const hashtagLookup = (slug, cookingUserId, typesInPriorityOrder) =>
  ruby.hashtag_lookup(slug, cookingUserId, typesInPriorityOrder);
const lookupAvatar = (p) =>
  avatarUtils.avatarImg(
    { size: "tiny", avatarTemplate: ruby.avatar_template(p) },
    getURL
  );
const formatUsername = (username) => ruby.format_username(username);
const lookupPrimaryUserGroup = (username) =>
  ruby.lookup_primary_user_group(username);
const getCurrentUser = (userId) => ruby.get_current_user(userId);

const MAX_CACHED_ENGINES = 4;
const engineCache = new Map();

let cachedPluginFeatures = null;
let cachedRequirejsEntriesCount = -1;
let emojiUnicodeReplacer = null;

function getPluginFeatures() {
  const entriesCount = Object.keys(globalThis.requirejs.entries).length;
  if (!cachedPluginFeatures || entriesCount !== cachedRequirejsEntriesCount) {
    cachedPluginFeatures = loadPluginFeatures();
    cachedRequirejsEntriesCount = entriesCount;
    engineCache.clear();
  }
  return cachedPluginFeatures;
}

function buildEmojiUnicodeReplacer(replacements) {
  const regexp = new RegExp(emojiReplacementRegex, "g");
  return function (text) {
    return text
      .replace(regexp, (match, index) => {
        const replacement =
          replacements[match] || replacements[match.replace(/\uFE0F$/, "")];
        if (!replacement) {
          return match;
        }

        const prefix = /\B/.test(text.charAt(index - 1)) ? "" : "\u200B";
        return `${prefix}:${replacement}:`;
      })
      .replace(/\uFE0F/g, "");
  };
}

export class PrettyTextRubyInterface {
  static cook(text, optInput) {
    runtime.paths = optInput.paths || {};
    runtime.avatarSizes = optInput.avatar_sizes;
    cachedPluginFeatures = null;
    cachedRequirejsEntriesCount = -1;
    engineCache.clear();
    return this.#buildEngine(optInput, loadPluginFeatures()).cook(text);
  }

  static cookWithEngine(engineId, text, cookOpts, engineOptionsJsonOrNull) {
    runtime.paths = cookOpts.paths || {};
    runtime.avatarSizes = cookOpts.avatar_sizes;
    getPluginFeatures();

    let engine;
    if (engineOptionsJsonOrNull) {
      const [clientSettingsJson, otherEngineOptionsJson] =
        engineOptionsJsonOrNull;
      const optInput = Object.assign(
        {},
        JSON.parse(otherEngineOptionsJson),
        cookOpts,
        { siteSettings: JSON.parse(clientSettingsJson) }
      );
      engine = this.#buildEngine(optInput);
      engineCache.set(engineId, engine);
      if (engineCache.size > MAX_CACHED_ENGINES) {
        engineCache.delete(engineCache.keys().next().value);
      }
    } else {
      engine = engineCache.get(engineId);
      if (!engine) {
        return null;
      }
      engineCache.delete(engineId);
      engineCache.set(engineId, engine);
      engine.rebindCookOptions(cookOpts);
    }

    try {
      return engine.cook(text);
    } catch (error) {
      engineCache.delete(engineId);
      throw error;
    }
  }

  static scanBBCodeTags(raw, tag) {
    return scanBBCodeTags(raw, tag);
  }

  static markBBCodeTags(raw, tag, attribute, prefix, candidate) {
    return markBBCodeTags(raw, tag, attribute, prefix, candidate);
  }

  static rewriteBBCodeTag(raw, tag, candidate, expectedOpening, changes) {
    return rewriteBBCodeTag(raw, tag, candidate, expectedOpening, changes);
  }

  static sanitize(html, allowListOptions) {
    return sanitizeHtml(html, new AllowLister(allowListOptions));
  }

  static avatarImg(avatarTemplate, size, paths, avatarSizes) {
    runtime.paths = paths || {};
    runtime.avatarSizes = avatarSizes;
    return avatarUtils.avatarImg({ size, avatarTemplate }, getURL);
  }

  static setUnicode(replacements) {
    emojiUnicodeReplacer = buildEmojiUnicodeReplacer(replacements);
    engineCache.clear();
  }

  static resetTranslations() {
    resetTranslationTree();
  }

  static performEmojiUnescape(text, options) {
    runtime.paths = options.paths || {};
    options.getURL = getURL;
    return performEmojiUnescape(text, options);
  }

  static performEmojiEscape(text, options) {
    return performEmojiEscape(text, options);
  }

  static scanHashtags(raw) {
    return scanHashtags(raw).map((candidate) => candidate.ref);
  }

  static spliceHashtags(raw, replacements) {
    return spliceHashtags(raw, replacements);
  }

  static #buildEngine(optInput, pluginFeatures = getPluginFeatures()) {
    optInput.getURL = getURL;
    optInput.getCurrentUser = getCurrentUser;
    optInput.lookupAvatar = lookupAvatar;
    optInput.lookupPrimaryUserGroup = lookupPrimaryUserGroup;
    optInput.formatUsername = formatUsername;
    optInput.getTopicInfo = getTopicInfo;
    optInput.hashtagLookup = hashtagLookup;
    optInput.lookupUploadUrls = lookupUploadUrls;
    optInput.emojiUnicodeReplacer = emojiUnicodeReplacer;

    const pt =
      DiscourseMarkdownIt.withCustomFeatures(pluginFeatures).withOptions(
        optInput
      );

    if (optInput.disableSanitizer) {
      pt.disableSanitizer();
    }

    return pt;
  }
}
