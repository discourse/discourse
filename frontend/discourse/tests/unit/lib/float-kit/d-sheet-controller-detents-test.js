import { settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import {
  sheetDimensions,
  stubAnimationFrames,
} from "discourse/tests/helpers/d-sheet-animation";
import {
  setupSheetControllerTest,
  stubLayout,
} from "discourse/tests/helpers/d-sheet-controller";
import { fixture } from "discourse/tests/helpers/qunit-helpers";

module("Unit | FloatKit | d-sheet controller | detents", function (hooks) {
  const { createController, openController, openSteppableController } =
    setupSheetControllerTest(hooks);

  function stubResizedLayout(controller, dimensions) {
    stubLayout(controller, dimensions);
    controller.detentMarkers = controller.detents.map(() =>
      fixture().appendChild(document.createElement("div"))
    );
  }

  async function openInstantStepController(frames) {
    const controller = openSteppableController();
    controller.configure({
      steppingAnimationSettings: { skip: true },
      swipe: false,
    });
    await frames.settle();
    controller.view = document.createElement("div");
    controller.contentWrapper = document.createElement("div");
    controller.scrollContainer = {
      scrollLeft: 0,
      scrollTop: 0,
      scrollTo() {},
    };
    controller.dimensions = sheetDimensions([25, 50, 100]);
    return controller;
  }

  test("geometry invalidation resets resize observation delivery", function (assert) {
    const controller = createController();

    sinon.spy(controller.observerManager, "resetResizeObservationCycle");
    controller.configure({ tracks: "top" });

    assert.true(
      controller.observerManager.resetResizeObservationCycle.calledOnce,
      "one configuration transaction restarts first-delivery handling once"
    );

    controller.configure({ tracks: "top" });

    assert.strictEqual(
      controller.observerManager.resetResizeObservationCycle.callCount,
      1,
      "an unchanged geometry option keeps the current observation cycle"
    );
  });

  test("resize remaps the resting segment to the nearest physical detent", function (assert) {
    const controller = createController();
    const newDimensions = {
      content: { travelAxis: { unitless: 100 } },
      exactProgressValueAtDetents: [0, 0.6, 0.95],
      progressValueAtDetents: [{ exact: 0 }, { exact: 0.6 }, { exact: 0.95 }],
    };

    stubResizedLayout(controller, newDimensions);
    sinon.stub(controller.animationTravel, "recalculateAndTravel");

    controller.configure({ swipe: false });
    controller.dimensions = {
      content: { travelAxis: { unitless: 100 } },
      exactProgressValueAtDetents: [0, 0.2, 0.55],
      progressValueAtDetents: [{ exact: 0 }, { exact: 0.2 }, { exact: 0.55 }],
    };
    controller.targetDetent = 2;
    openController(controller);
    controller.setSegment([2, 2]);

    controller.recalculateDimensionsFromResize();

    assert.deepEqual(
      controller.currentSegment,
      [1, 1],
      "the resized geometry wins over the previous detent index"
    );
    assert.strictEqual(
      controller.targetDetent,
      2,
      "resize remapping preserves the configured opening detent"
    );
    assert.strictEqual(
      controller.lastProcessedProgress,
      0.6,
      "progress is synchronized to the remapped detent"
    );
    assert.true(
      controller.animationTravel.recalculateAndTravel.calledOnceWithExactly(1),
      "the correction travels to the remapped index"
    );
  });

  test("resize waits for a disconnected marker to rejoin the sheet", function (assert) {
    const controller = openSteppableController();
    const previous = sheetDimensions([25, 50, 100]);
    const resized = sheetDimensions([30, 60, 120]);
    stubResizedLayout(controller, resized);
    controller.dimensions = previous;
    const marker = controller.detentMarkers[1];

    marker.remove();
    controller.recalculateDimensionsFromResize();
    assert.strictEqual(controller.dimensions, previous);

    fixture().append(marker);
    controller.recalculateDimensionsFromResize();
    assert.strictEqual(controller.dimensions, resized);
  });

  test("a resize during a step does not cancel the accepted destination", async function (assert) {
    const frames = stubAnimationFrames();
    const controller = await openInstantStepController(frames);
    stubResizedLayout(controller, sheetDimensions([30, 60, 120]));
    controller.configure({
      onTravelStart: () => controller.recalculateDimensionsFromResize(),
      onTravelEnd: () => assert.step("finished"),
    });

    controller.stepToDetent(3);
    await frames.settle();

    assert.deepEqual(
      controller.currentSegment,
      [3, 3],
      "travel reaches its destination"
    );
    assert.false(controller.isStepping, "the sheet accepts further steps");
    assert.verifySteps(["finished"]);
  });

  for (const [label, interrupt] of [
    ["a touch", (sheet) => sheet.handleTouchStart()],
    ["a competing step", (sheet) => sheet.stepToDetent(2)],
  ]) {
    test(`${label} before paint preserves the accepted destination`, async function (assert) {
      const frames = stubAnimationFrames();
      const controller = openSteppableController();
      await frames.settle();
      const changes = [];
      controller.configure({
        onActiveDetentChange: (detent) => changes.push(detent),
      });

      controller.stepToDetent(3);
      interrupt(controller);

      assert.true(
        controller.isStepping,
        "the initial request has been accepted"
      );
      assert.deepEqual(changes, [], "the request is waiting for its frame");
      await frames.settle();
      assert.deepEqual(
        changes,
        [3],
        "only the accepted destination is reported"
      );
    });
  }

  test("a cancelled step cannot finish a new step after reopening", async function (assert) {
    const frames = stubAnimationFrames();
    const controller = openSteppableController();
    await frames.settle();
    const travel = sinon.stub(controller.animationTravel, "animateToDetent");

    controller.stepToDetent(3);
    await frames.settle();
    const finishCancelledStep = travel.firstCall.args[1].onFinish;

    controller.handleSwipeOut();
    controller.open();
    controller.mount();
    controller.setSegment([1, 1]);
    controller.finishOpening();
    await frames.settle();

    controller.stepToDetent(2);
    await frames.settle();
    assert.true(
      travel.secondCall.calledWith(2),
      "the new sheet starts its own step"
    );

    finishCancelledStep();
    assert.true(controller.isStepping, "the new step remains in flight");
    travel.secondCall.args[1].onFinish();
    assert.false(
      controller.isStepping,
      "only the current completion settles the step"
    );
  });

  function openWithDetentChanges() {
    const calls = [];
    const controller = createController();

    controller.configure({
      onActiveDetentChange: (detent) => calls.push(detent),
      swipe: false,
    });
    openController(controller);
    return { controller, calls };
  }

  test("ignores swipe-out notifications after leaving open", function (assert) {
    const { controller, calls } = openWithDetentChanges();

    controller.handleSwipeOut();
    controller.handleSwipeOut();

    assert.deepEqual(
      calls,
      [0],
      "only the accepted open-to-closed transition reports dismissal"
    );
    assert.true(
      controller.isClosedPending,
      "a stale swipe-out leaves the pending lifecycle unchanged"
    );
  });

  test("reports active detents at each accepted close stage", async function (assert) {
    const frames = stubAnimationFrames();
    const { controller, calls } = openWithDetentChanges();
    controller.setSegment([1, 1]);
    await Promise.resolve();
    calls.length = 0;

    controller.setSegment([0, 0]);
    controller.currentSegment = [1, 1];

    controller.close();

    assert.deepEqual(calls, [0], "accepted dismissal reports immediately");

    await Promise.resolve();

    assert.deepEqual(
      calls,
      [0, 0],
      "dismissal and the queued manual rest each report zero once"
    );

    await frames.settle();

    assert.deepEqual(
      calls,
      [0, 0, 0],
      "closing travel reports its programmatic target"
    );
  });

  function travelCallbacks(assert) {
    return {
      onActiveDetentChange: (detent) => assert.step(`active:${detent}`),
      onTravel: () => assert.step("travel"),
      onTravelRangeChange: ({ start, end }) =>
        assert.step(`range:${start}-${end}`),
    };
  }

  test("queues resting segment notifications after travel", async function (assert) {
    const controller = createController();
    controller.configure(travelCallbacks(assert));

    controller.setSegment([1, 1]);
    controller.notifyTravel(1);

    assert.deepEqual(
      controller.currentSegment,
      [1, 1],
      "the internal segment updates synchronously"
    );
    assert.verifySteps(
      ["travel"],
      "travel is reported before queued segment notifications"
    );

    await Promise.resolve();

    assert.verifySteps(
      ["range:1-1", "active:1"],
      "range and resting detent changes run in the following microtask"
    );

    controller.setSegment([1, 1]);
    await Promise.resolve();

    assert.verifySteps(
      [],
      "an unchanged segment does not repeat public notifications"
    );
  });

  test("reports no range without a newly detected segment", function (assert) {
    const controller = createController();
    const progressAtDetents = [0, 0.5, 1];
    let payload;

    controller.dimensions = { exactProgressValueAtDetents: progressAtDetents };
    controller.configure({
      onTravel: (travel) => {
        payload = travel;
      },
    });
    controller.setSegment([1, 2]);

    controller.notifyTravel(0.75);

    assert.deepEqual(
      payload,
      {
        progress: 0.75,
        range: undefined,
        progressAtDetents,
      },
      "travel preserves the absence of a range and includes detent progress"
    );
  });

  test("releases programmatic detent suppression at the destination segment", async function (assert) {
    const frames = stubAnimationFrames();
    const controller = openController();
    await frames.settle();
    controller.configure({ ...travelCallbacks(assert), swipe: false });
    controller.animationTravel.animateToDetent = (detent) => {
      controller.setSegment([detent, detent]);
      controller.notifyTravel(detent);
    };

    controller.stepToDetent(1);
    await settled();
    frames.flush();

    assert.verifySteps(
      ["active:1", "travel"],
      "the programmatic detent is reported immediately before travel"
    );

    await Promise.resolve();

    assert.verifySteps(
      ["range:1-1"],
      "the queued destination segment consumes the immediate notification"
    );

    controller.setSegment([0, 1]);
    controller.setSegment([0, 0]);
    await Promise.resolve();

    assert.verifySteps(
      ["range:0-1", "range:0-0", "active:0"],
      "manual resting changes notify before the travel lifecycle completes"
    );
  });

  test("instant travel releases programmatic detent suppression", async function (assert) {
    const frames = stubAnimationFrames();
    const calls = [];
    const controller = await openInstantStepController(frames);
    controller.configure({
      onActiveDetentChange: (detent) => calls.push(detent),
    });

    controller.stepToDetent(2);
    await frames.settle();

    assert.deepEqual(
      calls,
      [2],
      "instant resting travel is not reported twice"
    );

    controller.setSegment([0, 1]);
    controller.setSegment([0, 0]);
    await Promise.resolve();

    assert.deepEqual(
      calls,
      [2, 0],
      "instant travel releases suppression after its segment settles"
    );
  });

  test("a no-dimension travel retains suppression until its destination settles", async function (assert) {
    const frames = stubAnimationFrames();
    const { controller, calls } = openWithDetentChanges();
    await frames.settle();
    controller.stepToDetent(1);
    await frames.settle();

    controller.setSegment([0, 1]);
    controller.setSegment([1, 1]);
    await Promise.resolve();

    assert.deepEqual(
      calls,
      [1],
      "the destination rest consumes the immediate notification"
    );

    controller.setSegment([0, 1]);
    controller.setSegment([0, 0]);
    await Promise.resolve();

    assert.deepEqual(calls, [1, 0], "later manual resting changes notify");
  });

  test.each(
    "invalid detent indices cannot start a step",
    [1.5, "2"],
    async function (assert, value) {
      const frames = stubAnimationFrames();
      const controller = openSteppableController();
      await frames.settle();
      const travel = sinon.stub(controller.animationTravel, "animateToDetent");

      controller.configure({ activeDetent: value });
      controller.stepToDetent(value);
      await frames.settle();

      assert.true(travel.notCalled);
      assert.false(controller.isStepping);
      assert.strictEqual(controller.activeDetent, 1);
    }
  );

  test("resolves opening detents from integer configuration", function (assert) {
    const controller = createController();

    controller.configure({
      activeDetent: 3,
      defaultActiveDetent: 2,
    });
    assert.strictEqual(
      controller.targetDetent,
      2,
      "an integer default takes precedence"
    );

    controller.configure({
      activeDetent: 4,
      defaultActiveDetent: undefined,
    });
    assert.strictEqual(
      controller.targetDetent,
      4,
      "a positive integer controlled value is used without a default"
    );

    controller.configure({ activeDetent: null });
    assert.strictEqual(
      controller.targetDetent,
      3,
      "an invalid controlled value falls back to its initial valid value"
    );

    controller.configure({ activeDetent: 2.5 });
    assert.strictEqual(
      controller.targetDetent,
      3,
      "a fractional controlled value is not an animation destination"
    );

    const controllerWithoutInitialDetent = createController();
    controllerWithoutInitialDetent.configure({ activeDetent: undefined });
    controllerWithoutInitialDetent.configure({ activeDetent: 2 });
    assert.strictEqual(
      controllerWithoutInitialDetent.targetDetent,
      2,
      "a later positive integer controlled value is accepted"
    );

    controllerWithoutInitialDetent.configure({ activeDetent: "2" });
    assert.strictEqual(
      controllerWithoutInitialDetent.targetDetent,
      1,
      "an invalid value falls back to one without an initial valid value"
    );

    controllerWithoutInitialDetent.configure({
      activeDetent: 2,
      defaultActiveDetent: 0,
    });
    assert.strictEqual(
      controllerWithoutInitialDetent.targetDetent,
      0,
      "integer defaults accept zero"
    );
  });

  test("controlled detent echoes do not repeat an in-flight step", async function (assert) {
    const frames = stubAnimationFrames();
    const controller = openSteppableController();
    await frames.settle();
    const changes = [];
    controller.configure({
      onActiveDetentChange: (detent) => {
        changes.push(detent);
        controller.configure({ activeDetent: detent });
      },
    });
    const travel = sinon.stub(controller.animationTravel, "animateToDetent");

    controller.stepToDetent(2);
    await frames.settle();

    assert.deepEqual(changes, [2], "the requested detent reports once");
    assert.true(
      travel.calledOnceWith(2),
      "echoing the controlled value does not enqueue the same step"
    );
  });

  test("normalized detents keep stable identity until configuration changes", function (assert) {
    const controller = createController();
    const initialDetents = controller.detents;

    assert.strictEqual(
      controller.detents,
      initialDetents,
      "repeated reads reuse the normalized detents"
    );

    controller.detents = ["50vh"];

    assert.notStrictEqual(
      controller.detents,
      initialDetents,
      "a new detent configuration invalidates the cached normalization"
    );
    assert.deepEqual(
      controller.detents,
      ["50vh", "var(--d-sheet-content-travel-axis)"],
      "the content-size detent still comes last"
    );
  });

  test("treats an empty detents string as absent", function (assert) {
    const controller = createController();

    controller.configure({ detents: "" });

    assert.deepEqual(
      controller.detents,
      ["var(--d-sheet-content-travel-axis)"],
      "an empty string keeps only the content detent"
    );
  });
});
