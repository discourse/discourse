import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import identifySource from "discourse/lib/source-identifier";

function supportsPrepareStackTrace() {
  let supported = false;
  const originalPrepareStackTrace = Error.prepareStackTrace;

  Error.prepareStackTrace = function (_error, structuredStackTrace) {
    supported = true;
    return structuredStackTrace.map((frame) => frame.toString()).join("\n");
  };

  try {
    void new Error().stack;
  } finally {
    Error.prepareStackTrace = originalPrepareStackTrace;
  }

  return supported;
}

module("Unit | Lib | source-identifier", function (hooks) {
  setupTest(hooks);

  test("keeps Error.stackTraceLimit finite during QUnit tests", function (assert) {
    assert.notStrictEqual(
      Error.stackTraceLimit,
      Infinity,
      "QUnit tests do not set an unbounded stack trace limit"
    );
  });

  if (Object.getOwnPropertyDescriptor(Error, "stackTraceLimit")?.configurable) {
    test("raises Error.stackTraceLimit while capturing a fresh stack and restores it", function (assert) {
      const descriptor = Object.getOwnPropertyDescriptor(
        Error,
        "stackTraceLimit"
      );
      const assignedLimits = [];
      let currentLimit = 0;

      Object.defineProperty(Error, "stackTraceLimit", {
        configurable: true,
        enumerable: descriptor.enumerable,
        get() {
          return currentLimit;
        },
        set(value) {
          assignedLimits.push(value);
          currentLimit = value;
        },
      });

      try {
        identifySource();
      } finally {
        Object.defineProperty(Error, "stackTraceLimit", descriptor);
      }

      assert.deepEqual(
        assignedLimits,
        [Infinity, 0],
        "raises a numeric stack trace limit to Infinity during capture and restores it"
      );
    });
  }

  if (supportsPrepareStackTrace()) {
    test("captures deep stacks when supported by the JS engine", function (assert) {
      const previousLimit = Error.stackTraceLimit;
      const originalPrepareStackTrace = Error.prepareStackTrace;
      Error.stackTraceLimit = 2;

      try {
        let capturedFrames = 0;
        Error.prepareStackTrace = function (_error, structuredStackTrace) {
          capturedFrames = structuredStackTrace.length;
          return structuredStackTrace
            .map((frame) => frame.toString())
            .join("\n");
        };

        const recurse = (depth) =>
          depth === 0 ? identifySource() : [recurse(depth - 1)][0];

        try {
          recurse(12);
        } finally {
          Error.prepareStackTrace = originalPrepareStackTrace;
        }

        assert.true(
          capturedFrames > 10,
          "captures full stack depth beyond the bounded Error.stackTraceLimit"
        );
        assert.strictEqual(
          Error.stackTraceLimit,
          2,
          "restores the prior Error.stackTraceLimit after capture"
        );
      } finally {
        Error.stackTraceLimit = previousLimit;
      }
    });
  }
});
