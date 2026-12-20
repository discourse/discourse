const TapReporter = require("testem/lib/reporters/tap_reporter");
const fs = require("fs");
const { execFileSync } = require("node:child_process");
const path = require("path");
const displayUtils = require("testem/lib/utils/displayutils");
const colors = require("@colors/colors/safe");
const {
  DeprecationStackResolver,
  buildReport,
  renderReportSummary,
} = require("./lib/deprecation-report");

require("./patch-testem-output")();
require("./patch-testem-browser-watchdog")();
require("./patch-testem-test-impact")();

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

/**
 * Label identifying which CI run group produced a report, so the artifacts of a
 * single workflow run stay distinguishable.
 *
 * @returns {string}
 */
function deprecationReportGroup() {
  const explicit = process.env.DEPRECATION_REPORT_GROUP;
  if (explicit) {
    return explicit.replace(/[^\w.-]+/g, "-");
  }

  if (process.env.THEME_TEST_PAGES) {
    return "frontend-themes";
  } else if (process.env.PLUGIN_TARGETS) {
    return "frontend-plugins";
  }

  return "frontend-core";
}

class Reporter extends TapReporter {
  failReports = [];
  deprecationCounts = new Map();
  deprecationCountsByOrigin = new Map();
  deprecationDetails = new Map();
  #shadowResolver;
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
    if (
      tag === "test-impact-failure" &&
      process.env.TEST_IMPACT_SHADOW === "1"
    ) {
      try {
        this.#shadowResolver ||= new DeprecationStackResolver();
        const frame = this.#shadowResolver
          .resolveStack(metadata.stack)
          .find(
            (item) =>
              item.resolved &&
              !item.approximate &&
              /-test\.g?[jt]s$/.test(item.file) &&
              fs.existsSync(path.join(REPO_ROOT, item.file))
          );
        fs.appendFileSync(
          path.join(
            REPO_ROOT,
            "tmp",
            `test-impact-failures-${process.pid}.jsonl`
          ),
          JSON.stringify({ location: frame?.file || null }) + "\n"
        );
      } catch (error) {
        this.out.write(`Could not record shadow failure: ${error.message}\n`);
      }
    } else if (tag === "increment-deprecation") {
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
    } else if (tag === "deprecation-details") {
      // Entries are reported when first seen and re-reported when their count
      // grows, so the highest count wins.
      for (const detail of metadata.details || []) {
        const existing = this.deprecationDetails.get(detail.key);
        if (!existing) {
          this.deprecationDetails.set(detail.key, detail);
        } else if (detail.count > existing.count) {
          existing.count = detail.count;
        }
      }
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

  reportDeprecations() {
    if (
      this.deprecationCounts.size === 0 &&
      this.deprecationDetails.size === 0
    ) {
      this.out.write("\n[Deprecation Counter] No deprecations logged\n\n");
      return;
    }

    const report = this.writeDeprecationReport();
    if (!report) {
      return;
    }

    this.out.write(
      `\n${renderReportSummary(report.document, {
        reportLocation: `\`${report.path}\``,
      })}\n`
    );

    if (process.env.GITHUB_ACTIONS && process.env.GITHUB_STEP_SUMMARY) {
      fs.appendFileSync(
        process.env.GITHUB_STEP_SUMMARY,
        `${renderReportSummary(report.document, {
          reportLocation:
            process.env.PUBLISH_JS_DEPRECATION_REPORT === "1"
              ? "the `js-deprecation-report` artifact"
              : undefined,
        })}\n`
      );
    }
  }

  /**
   * Writes the machine-readable report which pairs every deprecation with the
   * spec that triggered it and the source location it came from.
   *
   * @returns {?{path: string, document: Object}}
   */
  writeDeprecationReport() {
    const group = deprecationReportGroup();
    const dir =
      process.env.DEPRECATION_REPORT_DIR ||
      path.join(REPO_ROOT, "tmp", "deprecation-reports");

    let document;
    try {
      document = buildReport({
        group,
        entries: Array.from(this.deprecationDetails.values()),
        totals: Object.fromEntries(this.deprecationCounts),
        totalsByOrigin: Object.fromEntries(
          Array.from(this.deprecationCountsByOrigin, ([origin, counts]) => [
            origin,
            Object.fromEntries(counts),
          ])
        ),
      });
    } catch (error) {
      this.out.write(
        `\n[Deprecation Counter] Failed to build detailed report: ${error}\n`
      );
      return null;
    }

    fs.mkdirSync(dir, { recursive: true });

    const file = path.join(dir, `${group}-${process.pid}.json`);
    fs.writeFileSync(file, `${JSON.stringify(document, null, 2)}\n`);

    return { path: path.relative(REPO_ROOT, file), document };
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
      "--remote-debugging-port=0",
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
  const filters = JSON.parse(process.env.PLUGIN_FILE_FILTERS || "{}");
  module.exports.test_page = pluginTestPages.split(",").map((plugin) => {
    const page = `tests?hidepassed&target=${plugin}`;
    const filter = filters[plugin];
    if (!filter) {
      return page;
    }
    const paths = encodeURIComponent(filter)
      .replaceAll("%2F", "/")
      .replaceAll("%2C", ",");
    return `${page}&filePath=${paths}`;
  });
} else if (themeTestPages) {
  // avoid double-slash in paths
  module.exports.test_page = themeTestPages
    .split(",")
    .map((p) => p.replace(/^\//, ""));
}

module.exports.proxies["/*/*"] = { target, xfwd: true };

const flags = [];
if (process.env.TEST_IMPACT_RECORD === "1") {
  flags.push("test_impact");
}
if (process.env.TEST_IMPACT_SHADOW === "1") {
  flags.push("test_impact_shadow");
}
if (flags.length) {
  const suffix = flags.join("&");
  const pages = module.exports.test_page;
  module.exports.test_page = Array.isArray(pages)
    ? pages.map((page) => `${page}&${suffix}`)
    : `${pages}&${suffix}`;
}
