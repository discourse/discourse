const fs = require("node:fs");
const path = require("node:path");

// Chrome only reports a rule once per tracking session, even across deltas.
class RuleUsage {
  #send;
  #sheets = new Map();

  constructor(send) {
    this.#send = send;
  }

  async start() {
    await this.#send("DOM.enable");
    await this.#send("CSS.enable");
    await this.#send("CSS.startRuleUsageTracking");
  }

  added({ styleSheetId, sourceURL, isInline }) {
    if (!isInline && /^https?:/.test(sourceURL)) {
      const { pathname } = new URL(sourceURL);
      if (pathname.includes("/stylesheets/") && pathname.endsWith(".css")) {
        this.#sheets.set(styleSheetId, path.basename(pathname));
      }
    }
  }

  async take(restart) {
    const { ruleUsage } = await this.#send("CSS.stopRuleUsageTracking");
    if (restart) {
      await this.#send("CSS.startRuleUsageTracking");
    }
    const rules = {};
    for (const { styleSheetId, startOffset, endOffset, used } of ruleUsage) {
      const sheet = this.#sheets.get(styleSheetId);
      if (sheet && used) {
        (rules[sheet] ||= []).push([startOffset, endOffset]);
      }
    }
    return rules;
  }
}

// Read the build's own generated assets. No fetches of browser-supplied URLs.
function cssResolver(root, cache) {
  const { SourceMapConsumer } = require("source-map-js");
  const sheets = new Map();
  const resolved = new Map();
  if (fs.existsSync(cache)) {
    for (const file of fs.readdirSync(cache, { recursive: true })) {
      if (file.endsWith(".css.map")) {
        const css = file.slice(0, -4);
        sheets.set(path.basename(css), path.join(cache, css));
      }
    }
  }

  function index(sheet) {
    const filename = sheets.get(sheet);
    if (!filename || !fs.existsSync(filename)) {
      return [];
    }
    const text = fs.readFileSync(filename, "utf8");
    const starts = [0];
    for (const match of text.matchAll(/\n/g)) {
      starts.push(match.index + 1);
    }
    const map = new SourceMapConsumer(
      JSON.parse(fs.readFileSync(filename + ".map", "utf8"))
    );
    const sources = new Map();
    for (const source of map.sources) {
      const file = source.match(
        /(?:^|\/)((?:app\/assets\/stylesheets|plugins|themes)\/.+\.s?css)$/
      )?.[1];
      if (
        file &&
        !file.split("/").includes("..") &&
        fs.existsSync(path.join(root, file))
      ) {
        sources.set(source, file);
      }
    }
    const points = [];
    map.eachMapping(
      ({ source, originalLine, generatedLine, generatedColumn }) => {
        const file = sources.get(source);
        if (file && originalLine && generatedLine <= starts.length) {
          points.push([
            starts[generatedLine - 1] + generatedColumn,
            file,
            originalLine,
          ]);
        }
      }
    );
    return points;
  }

  return (rules) => {
    const lines = {};
    for (const [sheet, ranges] of Object.entries(rules)) {
      if (!resolved.has(sheet)) {
        resolved.set(sheet, index(sheet));
      }
      const points = resolved.get(sheet);
      let i = 0;
      // CSS ranges are half-open UTF-16 offsets. Walk their union once.
      for (const [start, end] of ranges.sort((a, b) => a[0] - b[0])) {
        while (i < points.length && points[i][0] < end) {
          const [offset, file, line] = points[i++];
          if (offset >= start) {
            (lines[file] ||= new Set()).add(line);
          }
        }
      }
    }
    return Object.fromEntries(
      Object.entries(lines).map(([file, hits]) => [
        file,
        [...hits].sort((a, b) => a - b),
      ])
    );
  };
}

module.exports = { RuleUsage, cssResolver };
