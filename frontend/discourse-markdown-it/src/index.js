import { rewriteBBCodeTag } from "./bbcode-rewriter.js";
import { cook as cookIt } from "./engine.js";
import DEFAULT_FEATURES from "./features/index.js";
import buildOptions from "./options.js";
import setup from "./setup.js";

function NOOP(ident) {
  return ident;
}

export default class DiscourseMarkdownIt {
  static withDefaultFeatures() {
    return this.withFeatures(DEFAULT_FEATURES);
  }

  static withCustomFeatures(features, omitFromDefault) {
    const omitIds = new Set(omitFromDefault);
    return this.withFeatures([
      ...DEFAULT_FEATURES.filter((f) => !omitIds.has(f.id)),
      ...features,
    ]);
  }

  static withFeatures(features) {
    const withOptions = (options) => this.withOptions(features, options);
    return { withOptions };
  }

  static withOptions(features, rawOptions) {
    const { options, siteSettings, state } = buildOptions(rawOptions);

    // note, this will mutate options due to the way the API is designed
    // may need a refactor
    setup(features, options, siteSettings, state);

    return new DiscourseMarkdownIt(options);
  }

  static minimal() {
    return this.withFeatures([]).withOptions({ siteSettings: {} });
  }

  constructor(options) {
    if (!options.setup) {
      throw new Error(
        "Cannot construct DiscourseMarkdownIt from raw options, " +
          "use DiscourseMarkdownIt.withOptions() instead"
      );
    }

    this.options = options;
  }

  get allowLister() {
    return this.options.allowLister;
  }

  get linkify() {
    return this.options.engine.linkify;
  }

  /**
   * Replaces the sanitizer with a pass-through, so `cook` renders whatever HTML
   * it is given. Only for trusted input: it drops the allow-lister, and with it
   * the normalization that lets `unhoistForCooked` tell a tag from text.
   */
  disableSanitizer() {
    this.options.sanitizer = this.options.discourse.sanitizer = NOOP;
  }

  cook(raw) {
    if (raw === undefined || raw === null) {
      return "";
    }

    raw = raw.toString();

    if (!raw || raw.length === 0) {
      return "";
    }

    let result;
    result = cookIt(raw, this.options);
    return result ? result : "";
  }

  parse(markdown, env = {}) {
    return this.options.engine.parse(markdown, env);
  }

  updateBBCodeAttributes(raw, tagName, attributes) {
    const token = this.parse(raw).find((item) => item.meta?.bbcode === tagName);
    if (!token) {
      return null;
    }

    const lineStart = raw
      .split(/(?<=\n)/)
      .slice(0, token.map[0])
      .join("").length;
    const start = raw.indexOf(token.markup, lineStart);
    if (start === -1) {
      return null;
    }

    return (
      raw.slice(0, start) +
      rewriteBBCodeTag(token.markup, tagName, 0, token.markup, attributes) +
      raw.slice(start + token.markup.length)
    );
  }

  sanitize(html) {
    return this.options.sanitizer(html).trim();
  }
}
