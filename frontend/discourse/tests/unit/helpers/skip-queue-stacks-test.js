import { _backburner } from "@ember/runloop";
import { module, test } from "qunit";
import skipQueueStacks from "discourse/tests/helpers/skip-queue-stacks";

module("Unit | Helper | skip-queue-stacks", function () {
  test("skips queue item stacks while preserving autorun, timer stacks, and scheduleOnce deduplication", async function (assert) {
    const backburner = new _backburner.constructor(["actions"]);
    backburner.DEBUG = true;
    skipQueueStacks(backburner);

    let scheduledCount = 0;
    let onceCount = 0;
    const incrementScheduled = () => scheduledCount++;
    const incrementOnce = () => onceCount++;

    backburner.schedule("actions", null, incrementScheduled);
    backburner.scheduleOnce("actions", null, incrementOnce);
    backburner.scheduleOnce("actions", null, incrementOnce);
    const timer = backburner.later(() => {}, 50);

    try {
      const debugInfo = backburner.getDebugInfo();
      const actionItems = debugInfo.instanceStack[0].actions;

      assert.true(
        Boolean(debugInfo.autorun?.stack),
        "autorun stack is preserved"
      );
      assert.strictEqual(
        actionItems.length,
        2,
        "scheduleOnce deduplicates repeated callbacks"
      );
      assert.strictEqual(
        actionItems[0].stack,
        "",
        "schedule omits stack capture"
      );
      assert.strictEqual(
        actionItems[1].stack,
        "",
        "scheduleOnce omits stack capture"
      );
      assert.true(
        Boolean(debugInfo.timers[0]?.stack),
        "later timer stack is preserved"
      );
      assert.true(backburner.DEBUG, "DEBUG remains enabled");

      await new Promise((resolve) => setTimeout(resolve, 0));

      assert.strictEqual(scheduledCount, 1, "scheduled callback ran");
      assert.strictEqual(onceCount, 1, "scheduleOnce callback ran once");
    } finally {
      backburner.cancel(timer);
      backburner.cancelTimers();
    }
  });

  test("preserves DEBUG for string method lookups that schedule timers", function (assert) {
    const backburner = new _backburner.constructor(["actions"]);
    backburner.DEBUG = true;
    skipQueueStacks(backburner);

    let timer;
    const target = {
      get callback() {
        timer = backburner.later(() => {}, 50);
        return () => {};
      },
    };

    backburner.run(() => {
      backburner.schedule("actions", target, "callback");
    });

    try {
      const debugInfo = backburner.getDebugInfo();
      assert.true(
        Boolean(debugInfo.timers[0]?.stack),
        "timer scheduled inside a string method getter keeps its stack"
      );
      assert.true(backburner.DEBUG, "DEBUG remains enabled");
    } finally {
      backburner.cancel(timer);
      backburner.cancelTimers();
    }
  });

  test("restores DEBUG after a scheduling error", function (assert) {
    const backburner = new _backburner.constructor(["actions"]);
    backburner.DEBUG = true;
    skipQueueStacks(backburner);

    backburner.run(() => {
      assert.throws(
        () => backburner.schedule("unknown_queue", () => {}),
        /doesn't exist/,
        "unknown queue throws"
      );
    });
    assert.true(backburner.DEBUG, "DEBUG is restored after an error");
  });
});
