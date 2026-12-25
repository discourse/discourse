import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import identifySource from "discourse/lib/source-identifier";

module("Unit | Lib | source-identifier", function (hooks) {
  setupTest(hooks);

  test("keeps Error.stackTraceLimit finite during QUnit tests", function (assert) {
    assert.notStrictEqual(
      Error.stackTraceLimit,
      Infinity,
      "QUnit tests do not set an unbounded stack trace limit"
    );
  });

  test("captures deep stacks when identifying source and restores Error.stackTraceLimit", function (assert) {
    const previousLimit = Error.stackTraceLimit;
    Error.stackTraceLimit = 2;

    try {
      let capturedFrames = 0;
      const originalPrepareStackTrace = Error.prepareStackTrace;

      Error.prepareStackTrace = function (_error, structuredStackTrace) {
        capturedFrames = structuredStackTrace.length;
        return structuredStackTrace.map((frame) => frame.toString()).join("\n");
      };

      const recurse = (depth) =>
        depth === 0 ? identifySource() : recurse(depth - 1);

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
});
