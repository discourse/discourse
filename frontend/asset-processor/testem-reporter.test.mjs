/* eslint-disable qunit/require-expect */
import { createRequire } from "node:module";
import { afterEach, expect, test, vi } from "vitest";

const require = createRequire(import.meta.url);

afterEach(() => vi.unstubAllGlobals());

test("count-only updates preserve deprecation details and the highest count", () => {
  vi.stubGlobal("fetch", vi.fn().mockResolvedValue({}));
  const { reporter: Reporter } = require("../discourse/testem.js");
  const reporter = new Reporter(true, { write() {} }, { get() {} });
  const detail = {
    key: "browser-deprecation",
    id: "reported.deprecation",
    origin: "core",
    stack: "source stack",
    module: "Unit | Lib | example",
    testName: "example test",
    testStack: "test stack",
    count: 1,
  };

  reporter.reportMetadata("deprecation-details", { details: [{ ...detail }] });
  reporter.reportMetadata("deprecation-details", {
    details: [{ key: detail.key, count: 3 }],
  });
  reporter.reportMetadata("deprecation-details", {
    details: [{ key: detail.key, count: 2 }],
  });

  expect([...reporter.deprecationDetails.values()]).toEqual([
    { ...detail, count: 3 },
  ]);
});

function totalsReporter(testPages) {
  vi.stubGlobal("fetch", vi.fn().mockResolvedValue({}));
  const { reporter: Reporter } = require("../discourse/testem.js");
  const output = { written: "" };
  const config = {
    get: (key) => (key === "test_page" ? testPages : undefined),
  };
  const reporter = new Reporter(
    true,
    { write: (text) => (output.written += text) },
    config
  );
  // On GitHub Actions the constructor opens an output group first.
  output.written = "";
  return { reporter, output };
}

test("prints the test total as soon as the only page reports it", () => {
  const { reporter, output } = totalsReporter(["tests?hidepassed"]);

  reporter.reportMetadata("test-total", { page: "/tests?a", total: 3 });

  expect(output.written).toBe("# total 3\n");
});

test("waits for every page before printing the sum of their totals", () => {
  const { reporter, output } = totalsReporter([
    "tests?theme=1",
    "tests?theme=2",
    "tests?theme=3",
  ]);

  reporter.reportMetadata("test-total", { page: "/tests?theme=1", total: 3 });
  reporter.reportMetadata("test-total", { page: "/tests?theme=1", total: 3 });
  reporter.reportMetadata("test-total", { page: "/tests?theme=2", total: 4 });
  expect(output.written).toBe("");

  reporter.reportMetadata("test-total", { page: "/tests?theme=3", total: 5 });
  reporter.reportMetadata("test-total", { page: "/tests?theme=2", total: 4 });

  expect(output.written).toBe("# total 12\n");
});

test("expands partitioned plugin targets into disjoint split test pages", () => {
  vi.stubGlobal("fetch", vi.fn().mockResolvedValue({}));
  const previous = process.env.PLUGIN_TARGETS;
  const resolved = require.resolve("../discourse/testem.js");

  try {
    process.env.PLUGIN_TARGETS = "discourse-ai:3,boards";
    delete require.cache[resolved];
    const config = require(resolved);

    expect(config.test_page).toEqual([
      "tests?hidepassed&target=discourse-ai&split=3&partition=1",
      "tests?hidepassed&target=discourse-ai&split=3&partition=2",
      "tests?hidepassed&target=discourse-ai&split=3&partition=3",
      "tests?hidepassed&target=boards",
    ]);
  } finally {
    delete require.cache[resolved];
    if (previous === undefined) {
      delete process.env.PLUGIN_TARGETS;
    } else {
      process.env.PLUGIN_TARGETS = previous;
    }
  }
});
