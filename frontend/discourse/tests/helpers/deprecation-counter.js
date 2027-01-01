import { registerDeprecationHandler } from "@ember/debug";
import DeprecationWorkflow from "discourse/deprecation-workflow";
import { bind } from "discourse/lib/decorators";
import {
  isDeprecationSilenced,
  registerDeprecationHandler as registerDiscourseDeprecationHandler,
} from "discourse/lib/deprecated";
import { isRailsTesting, isTesting } from "discourse/lib/environment";

/**
 * Set of deprecation IDs that should be skipped when counting deprecations.
 * @type {Set<string>}
 */
const skipCountIds = new Set();

// Detailed per-occurrence records are deduplicated and capped so a noisy
// deprecation in a hot code path can't blow up memory or the reporter payload.
const MAX_DETAIL_ENTRIES = 2000;
// Repeated stacks consume capture time without filling the detail-entry cap.
const MAX_STACK_CAPTURES = 10000;
// Deep enough to get past the runloop and computed-property machinery which sits
// between a deprecated getter and the code that actually called it.
const MAX_STACK_FRAMES = 60;

/**
 * Marks a deprecation ID to be skipped when counting deprecations during tests.
 * This is useful when you want to temporarily ignore specific deprecations
 * without affecting the deprecation counter.
 *
 * USE ONLY FOR TESTING PURPOSES
 *
 * @param {string} id - The deprecation ID to skip counting
 * @throws {Error} If called outside of a QUnit test environment
 * @example
 * skipCountingDeprecation('my-deprecation-id');
 */
export function skipCountingDeprecation(id) {
  if (!isTesting()) {
    throw new Error("skipCountingDeprecation can only be used in QUnit tests.");
  }

  skipCountIds.add(id);
}

/**
 * Restores counting for a previously skipped deprecation ID.
 * Use this to re-enable deprecation counting for a specific ID that was
 * previously excluded via skipCountingDeprecation.
 *
 * USE ONLY FOR TESTING PURPOSES
 *
 * @param {string} id - The deprecation ID to restore counting for
 * @throws {Error} If called outside of a QUnit test environment
 * @example
 * restoreCountingDeprecation('my-deprecation-id');
 */
export function restoreCountingDeprecation(id) {
  if (!isTesting()) {
    throw new Error("resetSkipDeprecations can only be used in QUnit tests.");
  }

  skipCountIds.delete(id);
}

export default class DeprecationCounter {
  counts = new Map();
  details = new Map();
  #origin = null;
  #qunit = null;
  #countsChanged = new Set();
  #instanceId = crypto.randomUUID();
  #stackCaptures = 0;
  #idsCountedInTest = null;

  get hasDeprecations() {
    return this.counts.size > 0;
  }

  reset() {
    this.counts.clear();
    this.details.clear();
    this.#countsChanged.clear();
    this.#stackCaptures = 0;
    this.#instanceId = crypto.randomUUID();
  }

  start(origin, qunit) {
    this.startDiscourseHandler(origin, qunit);
    this.startEmberHandler();
  }

  startDiscourseHandler(origin, qunit) {
    this.#origin = origin;
    this.#qunit = qunit;

    registerDiscourseDeprecationHandler(this.handleDiscourseDeprecation);
  }

  startEmberHandler() {
    registerDeprecationHandler(this.handleEmberDeprecation);
  }

  /**
   * Fails every test that adds a deprecation to the report. Runs which must stay
   * deprecation-free use it, so that a test which triggers a deprecation on
   * purpose has to opt out with `skipCountingDeprecation` instead of quietly
   * filling the report.
   *
   * @param {QUnit} qunit - The QUnit instance whose global hooks check each test.
   */
  failTestsThatCountDeprecations(qunit) {
    this.#idsCountedInTest = new Set();

    qunit.hooks.beforeEach(() => this.#idsCountedInTest.clear());
    qunit.hooks.afterEach((assert) => {
      for (const id of this.#idsCountedInTest) {
        assert.pushResult({
          result: false,
          actual: id,
          expected: undefined,
          message: `The deprecation "${id}" was added to the deprecation report by this test. Remove the deprecated usage, or, if the test triggers it on purpose, call skipCountingDeprecation("${id}") before it and restoreCountingDeprecation("${id}") after it.`,
        });
      }

      this.#idsCountedInTest.clear();
    });
  }

  shouldCount(id) {
    return (
      !skipCountIds.has(id) &&
      !isDeprecationSilenced(id) &&
      DeprecationWorkflow.shouldCount(id)
    );
  }

  @bind
  handleEmberDeprecation(message, options, next) {
    const { id } = options;

    if (this.shouldCount(id)) {
      this.incrementCount(id);
    }

    next(message, options);
  }

  @bind
  handleDiscourseDeprecation(message, options) {
    const id = options?.id || "discourse.(unknown)";

    if (this.shouldCount(id)) {
      this.incrementCount(id, options?.reportAtCallSite === true);
    }
  }

  incrementCount(id, reportAtCallSite = false) {
    const existingCount = this.counts.get(id) || 0;
    this.counts.set(id, existingCount + 1);
    this.#idsCountedInTest?.add(id);

    this.recordDetail(id, reportAtCallSite);

    if (window.Testem) {
      reportDeprecationToTestem(id, this.#origin);
    }
    if (isRailsTesting()) {
      // eslint-disable-next-line no-console
      console.count(`deprecation_id:${id}`); // origin will be identified using the spec metadata
    }
  }

  /**
   * Captures the call stack and the surrounding test context for a deprecation,
   * so the CI report can point at both the spec and the deprecated call site.
   * Identical occurrences are collapsed into a single entry with a count.
   */
  recordDetail(id, reportAtCallSite = false) {
    if (this.#stackCaptures >= MAX_STACK_CAPTURES) {
      return;
    }

    this.#stackCaptures++;
    const stack = captureStack();
    const currentTest = this.#qunit?.config?.current;
    const key = [
      this.#instanceId,
      reportAtCallSite,
      id,
      this.#origin,
      currentTest?.module?.name,
      currentTest?.testName,
      stack,
    ].join("\u0000");

    const existing = this.details.get(key);
    if (existing) {
      existing.count++;
      this.#countsChanged.add(key);
    } else {
      if (this.details.size >= MAX_DETAIL_ENTRIES) {
        return;
      }

      const detail = {
        key,
        id,
        reportAtCallSite,
        origin: this.#origin,
        module: currentTest?.module?.name,
        testName: currentTest?.testName,
        testStack: currentTest?.stack,
        stack,
        count: 1,
      };

      this.details.set(key, detail);

      // Reported straight away rather than batched: a deprecation raised outside a
      // test is followed by no `testDone`, and an end-of-run flush races the
      // browser teardown.
      if (window.Testem) {
        reportDeprecationDetailsToTestem([detail]);
      }
    }

    if (isRailsTesting()) {
      // System specs identify the spec themselves.
      // eslint-disable-next-line no-console
      console.log(
        `deprecation_detail:${JSON.stringify({ id, stack, reportAtCallSite })}`
      );
    }
  }

  /**
   * Hands over entries whose count has grown since they were first reported, so
   * the reporter can correct the totals it already holds.
   *
   * @returns {Array<{ key: string, count: number }>}
   */
  takeUpdatedCounts() {
    const updated = Array.from(this.#countsChanged, (key) =>
      this.details.get(key)
    );
    this.#countsChanged.clear();
    return updated.filter(Boolean).map(({ key, count }) => ({ key, count }));
  }

  generateTable() {
    const idColumn = "id";
    const countColumn = "count";

    const maxIdLength = Math.max(
      ...Array.from(this.counts.keys())
        .concat(idColumn)
        .map((k) => k.length)
    );

    let msg = `| ${idColumn.padEnd(maxIdLength)} |    ${countColumn} |\n`;
    msg += `| ${"".padEnd(maxIdLength, "-")} | -------- |\n`;

    for (const [id, count] of Array.from(this.counts.entries()).sort(
      ([id1], [id2]) => {
        // sort id alphabetically
        return id1.localeCompare(id2);
      }
    )) {
      const countString = count.toString();
      msg += `| ${id.padEnd(maxIdLength)} | ${countString.padStart(8)} |\n`;
    }

    return msg;
  }
}

function captureStack() {
  const previousLimit = Error.stackTraceLimit;

  try {
    // Browsers default to a handful of frames, which never reaches the caller.
    Error.stackTraceLimit = MAX_STACK_FRAMES;
    const { stack } = new Error();
    return stack || "";
  } finally {
    Error.stackTraceLimit = previousLimit;
  }
}

function reportDeprecationToTestem(id, origin) {
  window.Testem.useCustomAdapter(function (socket) {
    socket.emit("test-metadata", "increment-deprecation", {
      id,
      origin,
    });
  });
}

function reportDeprecationDetailsToTestem(details) {
  window.Testem.useCustomAdapter(function (socket) {
    socket.emit("test-metadata", "deprecation-details", { details });
  });
}

/**
 * Starts counting deprecations for a QUnit run or a system spec page.
 *
 * @param {Object} [options]
 * @param {QUnit} [options.QUnit] - The QUnit instance, in QUnit runs.
 * @param {string} [options.origin] - What the run tests, such as `core` or a plugin name.
 * @returns {DeprecationCounter} The counter, so the run can enforce stricter rules on it.
 */
let railsTestingCounter = null;

export function setupDeprecationCounter({ QUnit, origin } = {}) {
  // for system specs
  if (isRailsTesting()) {
    if (railsTestingCounter) {
      railsTestingCounter.reset();
      return railsTestingCounter;
    }

    railsTestingCounter = new DeprecationCounter();
    railsTestingCounter.start(origin, QUnit);
    return railsTestingCounter;
  }

  const deprecationCounter = new DeprecationCounter();

  if (QUnit) {
    // The counter has to see a deprecation before the handler which raises on
    // it, or anything that raises goes unrecorded and the suites which must stay
    // deprecation-free report nothing at all. Discourse handlers run in
    // registration order and Ember's run in reverse, so the counter registers
    // ahead of `configureRaiseOnDeprecation` for one and behind it for the
    // other.
    deprecationCounter.startDiscourseHandler(origin, QUnit);
    QUnit.begin(() => deprecationCounter.startEmberHandler());

    const flushCounts = () => {
      const updated = deprecationCounter.takeUpdatedCounts();
      if (window.Testem && updated.length > 0) {
        reportDeprecationDetailsToTestem(updated);
      }
    };

    QUnit.testDone(flushCounts);

    QUnit.done(() => {
      flushCounts();

      if (window.Testem) {
        return;
      } else if (deprecationCounter.hasDeprecations) {
        // eslint-disable-next-line no-console
        console.warn(
          `[Discourse Deprecation Counter] Test run completed with deprecations:\n\n${deprecationCounter.generateTable()}`
        );
      } else {
        // eslint-disable-next-line no-console
        console.log("[Discourse Deprecation Counter] No deprecations found");
      }
    });
  }

  return deprecationCounter;
}
