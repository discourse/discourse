const TapReporter = require("testem/lib/reporters/tap_reporter");
const fs = require("fs");
const { execFileSync } = require("node:child_process");
const path = require("path");
const displayUtils = require("testem/lib/utils/displayutils");
const colors = require("@colors/colors/safe");

require("./patch-testem-output")();
require("./patch-testem-browser-watchdog")();

const browser = process.env.TESTEM_DEFAULT_BROWSER || "Chrome";
const REPO_ROOT = path.resolve(__dirname, "..", "..");

function chromiumPath() {
  try {
    return execFileSync(path.join(REPO_ROOT, "script/test-chromium"), {
      cwd: REPO_ROOT,
      encoding: "utf8",
    }).trim();
  } catch (error) {
    throw new Error(
      "Chromium is unavailable. Run `script/test-chromium --install` and try again.",
      { cause: error }
    );
  }
}

class Reporter extends TapReporter {
  failReports = [];
  deprecationCounts = new Map();
  deprecationCountsByOrigin = new Map();
  #pageTestTotals = new Map();
  #printedTestTotal = null;
  #testPageCount;

  constructor(silent, out, config) {
    super(...arguments);

    this.#testPageCount = config.get("test_page")?.length ?? 1;

    // Colors are enabled automatically in dev env, just need to toggle them on in GH
    if (process.env.GITHUB_ACTIONS) {
      colors.enable();
    }

    if (process.env.GITHUB_ACTIONS) {
      this.out.write("::group:: Verbose QUnit test output\n");
    }
  }

  reportMetadata(tag, metadata) {
    if (tag === "increment-deprecation") {
      const { id, origin } = metadata;

      const currentCount = this.deprecationCounts.get(id) || 0;
      this.deprecationCounts.set(id, currentCount + 1);

      const originKey = origin || "unknown";
      if (!this.deprecationCountsByOrigin.has(originKey)) {
        this.deprecationCountsByOrigin.set(originKey, new Map());
      }
      const originMap = this.deprecationCountsByOrigin.get(originKey);
      const originCount = originMap.get(id) || 0;
      originMap.set(id, originCount + 1);
    } else if (tag === "summary-line") {
      this.out.write(`\n${metadata.message}\n`);
    } else if (tag === "test-total") {
      // Pages may run one after another, so print only once every page has
      // reported. A page that reports again replaces its earlier total.
      this.#pageTestTotals.set(metadata.page, metadata.total);
      if (this.#pageTestTotals.size < this.#testPageCount) {
        return;
      }

      let total = 0;
      for (const pageTotal of this.#pageTestTotals.values()) {
        total += pageTotal;
      }

      // A TAP comment, because a second `1..N` plan would break TAP consumers.
      if (total !== this.#printedTestTotal) {
        this.#printedTestTotal = total;
        this.out.write(`# total ${total}\n`);
      }
    } else {
      super.reportMetadata(...arguments);
    }
  }

  report(prefix, data) {
    if (data.failed) {
      this.failReports.push([prefix, data, this.id]);
    }

    super.report(prefix, data);
  }

  display(prefix, result) {
    if (this.willDisplay(result)) {
      this.showBrowserVersion(prefix);

      const rawString = displayUtils.resultString(
        this.id++,
        prefix,
        result,
        this.quietLogs,
        this.strictSpecCompliance
      );

      let string = this.reformatTapLine(rawString, prefix);

      const color = this.colorForResult(result);
      string = string.replace(/\n\s+---\n\s+browser\slog:[\S\s]+/, "\n");

      this.out.write(color(string));
    }
  }

  showBrowserVersion(prefix) {
    if (!prefix) {
      return;
    }

    this.shownBrowserVersions ??= new Set();
    if (!this.shownBrowserVersions.has(prefix)) {
      this.shownBrowserVersions.add(prefix);
      this.out.write(colors.gray(`# Launcher: ${prefix}\n`));
    }
  }

  reformatTapLine(rawString, prefix) {
    const newlineIndex = rawString.indexOf("\n");
    const firstLine =
      newlineIndex >= 0 ? rawString.slice(0, newlineIndex) : rawString;
    const rest = newlineIndex >= 0 ? rawString.slice(newlineIndex) : "";
    let line = firstLine;

    if (prefix) {
      const escaped = prefix.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
      line = line.replace(
        new RegExp(
          `^(ok|not ok|skip|todo) (\\d+) ${escaped} - (\\[\\d+ ms\\])`
        ),
        "$1 $2 $3"
      );
    }

    line = line.replace(
      /^(ok|not ok|skip|todo) (\d+) (\[\d+ ms\]) - Browser Id (\d+) - /,
      "$1 $2 #$4 $3 - "
    );

    return line + rest;
  }

  colorForResult(result) {
    if (result.todo || result.skipped) {
      return colors.yellow;
    } else if (result.passed) {
      return colors.green;
    } else {
      return colors.red;
    }
  }

  generateDeprecationTable() {
    const maxIdLength = Math.max(
      ...Array.from(this.deprecationCounts.keys()).map((k) => k.length)
    );

    let msg = this.buildTableHeader(["id", "count"], [maxIdLength, 5]);

    for (const [id, count] of this.deprecationCounts.entries()) {
      const countString = count.toString();
      msg += `| ${id.padEnd(maxIdLength)} | ${countString.padStart(5)} |\n`;
    }

    return msg;
  }

  generateDeprecationsByOriginTable() {
    const allDeprecationIds = this.collectAllDeprecationIds();
    const maxIdLength = Math.max(
      ...Array.from(allDeprecationIds).map((id) => id.length)
    );
    const origins = Array.from(this.deprecationCountsByOrigin.keys()).sort();
    const maxOriginLength = Math.max(...origins.map((o) => o.length), 6);

    let msg = this.buildTableHeader(
      ["origin", "id", "count"],
      [maxOriginLength, maxIdLength, 5]
    );

    for (const origin of origins) {
      const originMap = this.deprecationCountsByOrigin.get(origin);
      const sortedIds = Array.from(originMap.keys()).sort();

      for (const id of sortedIds) {
        const count = originMap.get(id);
        const countString = count.toString();
        msg += `| ${origin.padEnd(maxOriginLength)} | ${id.padEnd(maxIdLength)} | ${countString.padStart(5)} |\n`;
      }
    }

    return msg;
  }

  collectAllDeprecationIds() {
    const allIds = new Set();
    for (const originMap of this.deprecationCountsByOrigin.values()) {
      for (const id of originMap.keys()) {
        allIds.add(id);
      }
    }
    return allIds;
  }

  buildTableHeader(columnNames, columnWidths) {
    let header = "| ";
    let separator = "| ";

    for (let i = 0; i < columnNames.length; i++) {
      const name = columnNames[i];
      const width = columnWidths[i];
      header += `${name.padEnd(width)} | `;
      separator += `${"".padEnd(width, "-")} | `;
    }

    return header + "\n" + separator + "\n";
  }

  reportDeprecations() {
    if (this.deprecationCounts.size === 0) {
      this.out.write("\n[Deprecation Counter] No deprecations logged\n\n");
      return;
    }

    const table = this.generateDeprecationTable();
    let deprecationMessage =
      "[Deprecation Counter] Test run completed with deprecations:\n\n" + table;

    let originTable = null;
    if (this.deprecationCountsByOrigin.size > 0) {
      originTable = this.generateDeprecationsByOriginTable();
      deprecationMessage += "\nDeprecations by test origin:\n\n" + originTable;
    }

    this.writeGitHubSummary(table, originTable);
    this.out.write(`\n${deprecationMessage}\n\n`);
  }

  writeGitHubSummary(table, originTable) {
    if (!process.env.GITHUB_ACTIONS || !process.env.GITHUB_STEP_SUMMARY) {
      return;
    }

    let jobSummary =
      "### ⚠️ JS Deprecations\n\nTest run completed with deprecations:\n\n";
    jobSummary += table;

    if (originTable) {
      jobSummary += "\n\nDeprecations by test origin:\n\n" + originTable;
    }

    jobSummary += "\n\n";

    fs.appendFileSync(process.env.GITHUB_STEP_SUMMARY, jobSummary);
  }

  finish() {
    if (process.env.GITHUB_ACTIONS) {
      this.out.write("::endgroup::");
    }

    super.finish();

    this.reportDeprecations();

    if (this.failReports.length > 0) {
      this.out.write("\nFailures:\n\n");

      this.failReports.forEach(([prefix, data, id]) => {
        if (process.env.GITHUB_ACTIONS) {
          this.out.write(`::error ::QUnit Test Failure: ${data.name}\n`);
        }

        this.id = id;
        super.report(prefix, data);
      });
    }
  }
}

module.exports = {
  test_page: "tests?hidepassed",
  disable_watching: true,
  launch_in_ci: [browser],
  tap_failed_tests_only: false,
  parallel: parseInt(process.env.QUNIT_PARALLEL || 1, 10),
  socket_server_options: {
    maxHttpBufferSize: 1e8, // 100MB
  },
  browser_start_timeout:
    process.env.QUNIT_BROWSER_WATCHDOG === "1"
      ? parseInt(process.env.QUNIT_BROWSER_START_TIMEOUT, 10)
      : 120,
  browser_disconnect_timeout: 30,
  chrome_stderr_info_only: true,
  browser_args: {
    Chrome: [
      // The test container runs Chromium without its own sandbox.
      "--no-sandbox",
      process.env.QUNIT_HEADLESS === "0" ? null : "--headless=new",
      "--disable-dev-shm-usage",
      "--disable-software-rasterizer",
      "--disable-search-engine-choice-screen",
      "--disable-features=WebUIOmniboxPopup,WebUIOmniboxAimPopup",
      "--mute-audio",
      `--remote-debugging-port=${process.env.CI ? 0 : 3001}`,
      "--window-size=1440,900",
      "--enable-precise-memory-info",
      "--js-flags=--max_old_space_size=4096 --no-enable-lazy-source-positions",
      "--disable-background-networking",
      // Without it, macOS asks for the login keychain password whenever Chromium needs its
      // storage encryption key.
      "--use-mock-keychain",
    ].filter(Boolean),
    Firefox: ["-headless", "--width=1440", "--height=900"],
  },
  reporter: Reporter,
};

if (browser === "Chrome") {
  module.exports.browser_paths = { Chrome: chromiumPath() };
}

if (process.env.TESTEM_FIREFOX_PATH) {
  module.exports.browser_paths ||= {};
  module.exports.browser_paths.Firefox = process.env.TESTEM_FIREFOX_PATH;
}

const target = `http://127.0.0.1:${process.env.UNICORN_PORT || "3000"}`;

fetch(`${target}/about.json`).catch(() => {
  // eslint-disable-next-line no-console
  console.error(
    colors.red(
      `Error connecting to Rails server on ${target}. Is it running? Use 'bin/qunit --standalone' or 'plugin:qunit' to start automatically.`
    )
  );
});

const pluginTestPages = process.env.PLUGIN_TARGETS;
const themeTestPages = process.env.THEME_TEST_PAGES;
module.exports.proxies = {};

if (pluginTestPages) {
  module.exports.test_page = pluginTestPages.split(",").map((plugin) => {
    return `tests?hidepassed&target=${plugin}`;
  });
} else if (themeTestPages) {
  // avoid double-slash in paths
  module.exports.test_page = themeTestPages
    .split(",")
    .map((p) => p.replace(/^\//, ""));
}

module.exports.proxies["/*/*"] = { target, xfwd: true };
