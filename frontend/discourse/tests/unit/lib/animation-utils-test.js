import { run } from "@ember/runloop";
import { getSettledState, settled } from "@ember/test-helpers";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";
import {
  waitForAnimationEnd,
  waitForPaint,
} from "discourse/lib/animation-utils";

module("Unit | Lib | animation-utils", function (hooks) {
  setupTest(hooks);

  hooks.beforeEach(function () {
    this.element = document.createElement("div");
    document.querySelector("#ember-testing").appendChild(this.element);
  });

  hooks.afterEach(function () {
    this.element.remove();
  });

  test("waitForAnimationEnd resolves when the animation ends", async function (assert) {
    this.element.style.animation = "none 9s";

    const started = performance.now();
    const waiting = waitForAnimationEnd(this.element);
    this.element.dispatchEvent(new Event("animationend"));
    await waiting;

    assert.true(
      performance.now() - started < 1000,
      "it does not wait for the animation's length"
    );
  });

  test("waitForAnimationEnd gives up after the animation's length when no end is reported", async function (assert) {
    this.element.style.animation = "none 0.2s 0.1s";
    let resolved = false;

    const started = performance.now();
    waitForAnimationEnd(this.element).then(() => (resolved = true));
    await settled();

    assert.true(resolved, "settled() waits for it");
    assert.true(
      performance.now() - started >= 340,
      "it waits for the duration and the delay, plus a margin"
    );
  });
});

module("Unit | Lib | animation-utils | waitForPaint", function (hooks) {
  setupTest(hooks);

  hooks.beforeEach(function () {
    this.sandbox = sinon.createSandbox();
    this.sandbox.stub(document, "hidden").value(false);
    this.frames = [];
    this.sandbox
      .stub(window, "requestAnimationFrame")
      .callsFake((callback) => this.frames.push(callback));
  });

  hooks.afterEach(function () {
    this.sandbox.restore();
  });

  test("waitForPaint resolves in a later run loop after the next frame", async function (assert) {
    const clock = this.sandbox.useFakeTimers({
      now: Date.now(),
      toFake: ["Date", "setTimeout", "clearTimeout"],
    });
    const started = clock.now;
    const waiting = waitForPaint();

    let resolved = false;
    const resolutionTime = waiting.then(() => {
      resolved = true;
      return clock.now - started;
    });

    await clock.tickAsync(0);
    assert.false(
      resolved,
      "focus cannot race ahead of the next animation frame"
    );
    assert.true(
      this.frames.length > 0,
      "the paint boundary observes an actual animation frame"
    );

    run(() => {
      this.frames.splice(0).forEach((callback) => callback(performance.now()));
    });
    // Drain promise wrappers while timers are frozen, so a frame-only wait cannot pass.
    await Promise.resolve()
      .then(() => {})
      .then(() => {})
      .then(() => {});
    assert.false(
      resolved,
      "the frame callback alone cannot release focus before a later run loop"
    );

    await clock.runAllAsync();
    assert.true(
      resolved,
      "focus can resume once the frame and later run loop have completed"
    );
    assert.true(
      (await resolutionTime) < 100,
      "a delivered frame releases focus before the missing-frame fallback"
    );
  });

  test("waitForPaint does not wait for a frame in a hidden document", async function (assert) {
    this.sandbox.restore();
    this.sandbox.stub(document, "hidden").value(true);
    this.sandbox
      .stub(window, "requestAnimationFrame")
      .callsFake((callback) => this.frames.push(callback));

    const waiting = waitForPaint();

    try {
      const result = await Promise.race([
        waiting.then(() => "resolved"),
        new Promise((resolve) => setTimeout(() => resolve("waiting"), 0)),
      ]);
      assert.strictEqual(
        result,
        "resolved",
        "background tabs do not strand focus waiting for a frame they cannot paint"
      );
    } finally {
      this.frames.splice(0).forEach((callback) => callback(performance.now()));
      await waiting;
    }
  });

  test("waitForPaint falls back after about 100 ms when no frame arrives", async function (assert) {
    const clock = this.sandbox.useFakeTimers({
      now: Date.now(),
      toFake: ["Date", "setTimeout", "clearTimeout"],
    });
    const waiting = waitForPaint();

    let resolved = false;
    waiting.then(() => (resolved = true));
    await clock.tickAsync(90);
    assert.false(
      resolved,
      "an undelivered frame still gets its opportunity before focus returns"
    );
    await clock.tickAsync(30);
    assert.true(
      resolved,
      "a stalled animation frame cannot strand keyboard focus beyond the fallback"
    );
    await clock.runAllAsync();
    await waiting;
  });

  test("a frame delivered after the fallback leaves no pending run-loop timers", async function (assert) {
    const frames = new Map();
    let frameId = 0;
    window.requestAnimationFrame.callsFake((callback) => {
      const id = ++frameId;
      frames.set(id, callback);
      return id;
    });
    this.sandbox
      .stub(window, "cancelAnimationFrame")
      .callsFake((id) => frames.delete(id));
    const clock = this.sandbox.useFakeTimers({
      now: Date.now(),
      toFake: ["Date", "setTimeout", "clearTimeout"],
    });
    const waiting = waitForPaint();

    try {
      assert.true(frames.size > 0, "the paint wait requests a frame");
      await clock.tickAsync(120);
      await waiting;
      assert.false(
        getSettledState().hasPendingTimers,
        "the fallback leaves no pending run-loop timers when it resolves"
      );

      run(() => {
        frames.forEach((callback) => callback(performance.now()));
        frames.clear();
      });

      assert.false(
        getSettledState().hasPendingTimers,
        "a late frame cannot schedule more run-loop work after the fallback resolves"
      );
    } finally {
      await clock.runAllAsync();
      await waiting;
    }
  });

  test("settled waits for waitForPaint through Ember test waiters", async function (assert) {
    assert.false(
      getSettledState().hasPendingWaiters,
      "the test starts without unrelated asynchronous work"
    );
    const waiting = waitForPaint();

    let resolved = false;
    waiting.then(() => (resolved = true));
    assert.true(
      getSettledState().hasPendingWaiters,
      "test interactions cannot settle while the paint boundary is pending"
    );

    let didSettle = false;
    const settling = settled().then(() => (didSettle = true));
    try {
      await Promise.resolve();
      assert.false(
        didSettle,
        "tests cannot observe completed focus restoration before the held frame runs"
      );
    } finally {
      this.frames.splice(0).forEach((callback) => callback(performance.now()));
      await settling;
      await waiting;
    }

    assert.true(
      resolved,
      "settled resolves only after the paint promise permits focus restoration"
    );
    assert.false(
      getSettledState().hasPendingWaiters,
      "completed paint waits do not block later user interactions in tests"
    );
  });
});
