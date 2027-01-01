import { settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import ObserverManager from "discourse/float-kit/components/d-sheet/observer-manager";
import { stubAnimationFrames } from "discourse/tests/helpers/d-sheet-animation";

function stubResizeObserver() {
  const observed = [];
  const unobserved = [];
  const observer = sinon.stub(window, "ResizeObserver").returns({
    observe(element) {
      observed.push(element);
    },
    unobserve(element) {
      unobserved.push(element);
    },
    disconnect() {},
  });

  return {
    observed,
    unobserved,
    resize(...targets) {
      const [callback] = observer.firstCall.args;
      callback(targets.map((target) => ({ target })));
    },
  };
}

module("Unit | FloatKit | d-sheet observer manager", function (hooks) {
  let observerManager;

  hooks.afterEach(function () {
    observerManager?.cleanup();
    observerManager = null;
    sinon.restore();
  });

  test("repeated swipe-out observations replace the pending frame and wheel listener", async function (assert) {
    const frames = stubAnimationFrames();
    const intersectionObserver = sinon
      .stub(window, "IntersectionObserver")
      .callsFake(() => ({
        disconnect() {},
        observe() {},
      }));
    const addEventListener = sinon.spy(window, "addEventListener");
    const removeEventListener = sinon.spy(window, "removeEventListener");

    const controller = {
      content: document.createElement("div"),
      domAttributes: {
        disableScrollSnap() {},
        hideForSwipeOut() {},
      },
      handleSwipeOut: sinon.spy(),
      isDestroyed: false,
      isDestroying: false,
      isOpen: true,
      swipeDisabled: false,
      swipeOutDisabledWithDetent: false,
      view: document.createElement("div"),
    };
    observerManager = new ObserverManager(controller);
    observerManager.setupIntersectionObserver();
    const [previousCallback] = intersectionObserver.firstCall.args;
    observerManager.setupIntersectionObserver();
    previousCallback([{ isIntersecting: false }]);
    assert.strictEqual(
      frames.size,
      0,
      "a stale observation cannot dismiss the reopened view"
    );

    window.dispatchEvent(new Event("wheel"));

    const [intersectionCallback] = intersectionObserver.lastCall.args;
    const observeSwipeOut = () =>
      intersectionCallback([{ isIntersecting: false }]);
    const blockingWheelListeners = () =>
      addEventListener
        .getCalls()
        .filter(({ args }) => args[0] === "wheel" && args[2]?.passive === false)
        .map(({ args }) => args[1]);
    const listenerWasRemoved = (listener) =>
      removeEventListener.calledWith("wheel", listener);

    observeSwipeOut();
    const firstFrame = window.requestAnimationFrame.firstCall.returnValue;
    observeSwipeOut();

    assert.true(
      window.cancelAnimationFrame.calledOnceWithExactly(firstFrame),
      "a replacement observation cancels the previous frame"
    );
    assert.strictEqual(frames.size, 1, "only the latest frame is pending");

    frames.flush();
    const firstWheelListener = blockingWheelListeners()[0];

    observeSwipeOut();
    frames.flush();
    const secondWheelListener = blockingWheelListeners()[1];

    assert.true(
      listenerWasRemoved(firstWheelListener),
      "a replacement wheel sequence releases its previous listener"
    );

    await settled();

    assert.true(
      controller.handleSwipeOut.calledOnce,
      "only the replacement wheel timer can trigger swipe-out"
    );
    assert.true(
      listenerWasRemoved(secondWheelListener),
      "the completed sequence releases its listener"
    );

    observeSwipeOut();
    frames.flush();
    const cleanupWheelListener = blockingWheelListeners()[2];
    observeSwipeOut();
    assert.strictEqual(
      frames.size,
      1,
      "the last observation schedules a frame"
    );

    observerManager.cleanup();
    observerManager = null;
    await settled();

    assert.strictEqual(
      frames.size,
      0,
      "cleanup cancels the pending replacement frame"
    );
    assert.true(
      listenerWasRemoved(cleanupWheelListener),
      "cleanup releases the active wheel listener"
    );
    assert.true(
      controller.handleSwipeOut.calledOnce,
      "cleanup cancels the active wheel timer"
    );
  });

  test("detached resize targets are unobserved", function (assert) {
    const { observed, unobserved } = stubResizeObserver();
    const view = document.createElement("div");
    const content = document.createElement("div");
    const manager = new ObserverManager({ content, view });

    manager.setupResizeObserver({ onResize() {} });
    manager.unobserveResizeTarget(view);
    manager.unobserveResizeTarget(content);

    assert.deepEqual(observed, [view, content], "both targets are observed");
    assert.deepEqual(
      unobserved,
      [view, content],
      "both detached targets are released"
    );
  });

  test("distinguishes initial observations from resize corrections", function (assert) {
    const { observed, unobserved, resize } = stubResizeObserver();
    const events = [];
    const view = document.createElement("div");
    const content = document.createElement("div");
    const manager = new ObserverManager({ content, view });

    manager.setupResizeObserver({
      onInitialContentResize() {
        events.push("initial content");
      },
      onResize() {
        events.push("resize");
      },
    });

    resize(view, content);

    assert.deepEqual(
      events,
      ["initial content"],
      "the view is skipped and content is measured on their first delivery"
    );

    resize(view, content);

    assert.deepEqual(
      events,
      ["initial content", "resize", "resize"],
      "later observations request correction travel"
    );

    manager.resetResizeObservationCycle();

    assert.deepEqual(
      unobserved,
      [view, content],
      "reset releases both targets from the previous delivery cycle"
    );
    assert.deepEqual(
      observed,
      [view, content, view, content],
      "reset observes both targets again to request a fresh delivery"
    );

    resize(view, content);

    assert.deepEqual(
      events,
      ["initial content", "resize", "resize", "initial content"],
      "a reset treats the next geometry delivery as an initial observation"
    );

    resize(view, content);

    assert.deepEqual(
      events,
      [
        "initial content",
        "resize",
        "resize",
        "initial content",
        "resize",
        "resize",
      ],
      "correction travel resumes after the reset delivery"
    );
  });
});
