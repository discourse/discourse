import { settled } from "@ember/test-helpers";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";
import Controller from "discourse/float-kit/components/d-sheet/controller";
import DimensionCalculator from "discourse/float-kit/components/d-sheet/dimensions-calculator";
import { capabilities } from "discourse/services/capabilities";
import {
  sheetDimensions,
  stubAnimationFrames,
} from "discourse/tests/helpers/d-sheet-animation";
import { fixture } from "discourse/tests/helpers/qunit-helpers";

module("Unit | FloatKit | d-sheet controller", function (hooks) {
  setupTest(hooks);
  const controllers = [];

  hooks.afterEach(function () {
    for (const controller of controllers) {
      controller.cleanup();
    }
    controllers.length = 0;
    sinon.restore();
  });

  function createController() {
    const controller = new Controller();
    controllers.push(controller);
    return controller;
  }

  function openController(controller = createController()) {
    controller.open();
    controller.finishOpening();
    return controller;
  }

  function openSteppableController() {
    const controller = createController();
    controller.detents = ["25vh", "50vh"];
    openController(controller);
    controller.setSegment([1, 1]);
    return controller;
  }

  function stubLayout(controller, dimensions = sheetDimensions()) {
    controller.view = document.createElement("div");
    controller.content = document.createElement("div");
    controller.contentWrapper = document.createElement("div");
    controller.scrollContainer = document.createElement("div");
    sinon
      .stub(DimensionCalculator.prototype, "calculateDimensions")
      .returns(dimensions);
    return dimensions;
  }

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

  function scrollDimensions(progress) {
    return {
      exactProgressValueAtDetents: progress,
      progressValueAtDetents: progress.map((exact) => ({
        before: exact - 0.01,
        exact,
        after: exact + 0.01,
      })),
    };
  }

  function setupScroll(controller, progress = [0, 0.5, 1]) {
    controller.scrollContainer = { scrollTop: 0 };
    controller.dimensions = {
      ...scrollDimensions(progress),
      content: { travelAxis: { unitless: 100 } },
    };
  }

  function startScrollWithDeferredEnd(controller) {
    const schedule = sinon.stub(controller.timeoutManager, "schedule");
    controller.handleScrollStateChange();
    return schedule.firstCall.args[1];
  }

  function createStuckCorrectionController() {
    const controller = createController();

    controller.configure({
      detents: ["50vh"],
      swipeDismissal: false,
      swipeOvershoot: false,
    });
    openController(controller);
    setupScroll(controller);
    controller.currentSegment = [0, 1];

    return controller;
  }

  test("opening and closing use the latest animation settings", async function (assert) {
    const frames = stubAnimationFrames();
    const controller = createController();

    controller.configure({
      enteringAnimationSettings: { skip: false },
      exitingAnimationSettings: { skip: false },
    });
    controller.configure({ enteringAnimationSettings: { skip: true } });
    controller.open();

    assert.strictEqual(
      controller.staging,
      "open",
      "the latest entering setting skips travel"
    );
    await frames.settle();
    controller.setSegment([1, 1]);

    controller.configure({ exitingAnimationSettings: { skip: true } });
    controller.close();

    assert.true(
      controller.isClosedPending,
      "the latest exiting setting closes immediately"
    );
  });

  for (const skip of [false, true]) {
    test(`cleanup cancels a deferred ${skip ? "skipped" : "animated"} opening`, async function (assert) {
      const frames = stubAnimationFrames();
      const controller = createController();
      const travelEnd = sinon.spy();
      controller.configure({
        enteringAnimationSettings: { skip },
        onTravelEnd: travelEnd,
      });
      controller.open();
      await settled();

      assert.true(controller.isPresented, "the sheet has started opening");
      controller.cleanup();
      await frames.settle();

      assert.false(
        controller.isOpen,
        "the opening cannot complete after cleanup"
      );
      assert.false(
        travelEnd.called,
        "no travel completion leaks after cleanup"
      );
    });
  }

  test("cleanup cancels a deferred closing animation", async function (assert) {
    const frames = stubAnimationFrames();
    const controller = openController();
    controller.setSegment([1, 1]);
    const travelEnd = sinon.spy();
    controller.configure({
      exitingAnimationSettings: { skip: false },
      onTravelEnd: travelEnd,
    });
    controller.close();

    assert.true(controller.isClosing, "the sheet has started closing");
    controller.cleanup();
    await frames.settle();

    assert.false(
      travelEnd.called,
      "the closing travel cannot complete after cleanup"
    );
  });

  test("the Root receives presentation changes when opening and closing", function (assert) {
    const controller = createController();
    const presentedChanges = [];
    const rootComponent = {
      effectivePresented: false,
      present() {
        this.effectivePresented = true;
        presentedChanges.push(true);
      },
      dismiss() {
        this.effectivePresented = false;
        presentedChanges.push(false);
      },
    };

    controller.rootComponent = rootComponent;
    controller.open();
    rootComponent.effectivePresented = false;
    controller.close();
    controller.finishOpening();

    assert.false(
      rootComponent.effectivePresented,
      "completing an opening preserves the latest presentation request"
    );
    assert.true(
      controller.isOpen,
      "the opening completes without interruption"
    );

    rootComponent.effectivePresented = true;
    controller.setSegment([1, 1]);
    controller.close();
    assert.deepEqual(
      presentedChanges,
      [true, false],
      "the Root receives one notification for each accepted change"
    );
  });

  test("opening suppresses outside and Escape dismissal handlers", function (assert) {
    const store = this.owner.lookup("service:sheet-layer-store");
    const controller = createController();
    const outside = document.createElement("div");
    const clickOutside = sinon.spy();
    const escapeKeyDown = sinon.spy();
    const requestDismiss = sinon.spy();
    const preventDefault = sinon.spy();

    Object.defineProperty(controller, "requestDismiss", {
      configurable: true,
      value: requestDismiss,
    });
    controller.onClickOutside = clickOutside;
    controller.onEscapeKeyDown = escapeKeyDown;
    controller.open();
    document.body.append(outside);
    store.registerSheet(controller);

    try {
      store.consumeClickOutside({ target: outside });
      store.consumeEscapeKey({ preventDefault });

      assert.false(
        controller.canAcceptDismissRequest,
        "an opening sheet does not accept ambient dismissal"
      );
      assert.false(clickOutside.called, "click-outside callback is suppressed");
      assert.false(escapeKeyDown.called, "Escape callback is suppressed");
      assert.false(requestDismiss.called, "no dismissal is requested");
      assert.false(preventDefault.called, "Escape remains unconsumed");
    } finally {
      store.unregisterSheet(controller);
      outside.remove();
    }
  });

  test("WebKit uses a small spacer when swipe dismissal is disabled without detents", function (assert) {
    sinon.stub(Controller, "browserSupportsRequiredFeatures").get(() => true);
    sinon.stub(capabilities, "isWebKit").value(true);

    const sheetWithoutDetents = createController();
    sheetWithoutDetents.configure({
      swipeDismissal: false,
      swipeOvershoot: true,
    });
    openController(sheetWithoutDetents);

    assert.false(
      sheetWithoutDetents.swipeDisabled,
      "WebKit keeps swipe enabled when the small spacer can prevent dismissal"
    );
    assert.true(
      sheetWithoutDetents.webkitSmallSpacerMode,
      "the small-spacer coordinate system is enabled"
    );
    assert.false(
      sheetWithoutDetents.swipeOutDisabledWithDetent,
      "the detent-specific restriction stays disabled without detents"
    );

    const sheetWithDetents = createController();
    sheetWithDetents.configure({
      detents: ["50vh"],
      swipeDismissal: false,
      swipeOvershoot: true,
    });
    openController(sheetWithDetents);

    assert.false(sheetWithDetents.swipeDisabled, "detent swipe stays enabled");
    assert.false(
      sheetWithDetents.webkitSmallSpacerMode,
      "detents use their own dismissal boundary"
    );
    assert.true(
      sheetWithDetents.swipeOutDisabledWithDetent,
      "swipe-out is constrained at the first detent"
    );
  });

  test("explicit null disables swipe", function (assert) {
    sinon.stub(Controller, "browserSupportsRequiredFeatures").get(() => true);

    const controller = createController();

    controller.configure({ swipe: null });
    openController(controller);

    assert.true(
      controller.swipeDisabled,
      "a falsy explicit swipe option disables interaction while presented"
    );
  });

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

  test("clears persisted outlet styles when the sheet closes", async function (assert) {
    const controller = createController();
    const target = document.createElement("div");
    let restoreCount = 0;

    target.style.transform = "scale(0.9)";
    target.style.transformOrigin = "0 50%";
    controller.registerStackingAnimation({
      target,
      restorePersistedStyles() {
        restoreCount++;
        target.style.transform = "rotate(5deg)";
      },
    });

    openController(controller);
    controller.handleSwipeOut();
    await settled();

    assert.strictEqual(
      target.style.transform,
      "rotate(5deg)",
      "the lifecycle delegates restoration to the animation owner"
    );
    assert.notStrictEqual(
      target.style.transformOrigin,
      "",
      "the modifier-owned static value is retained"
    );

    target.style.transform = "scale(0.9)";
    controller.cleanup();

    assert.strictEqual(
      target.style.transform,
      "rotate(5deg)",
      "controller destruction delegates restoration to the animation owner"
    );
    assert.strictEqual(
      restoreCount,
      2,
      "each lifecycle boundary requests one ownership-aware restoration"
    );
  });

  test("entering skip completes the skipped opening lifecycle", async function (assert) {
    const animationFrames = stubAnimationFrames();
    const controller = createController();
    const statuses = [];

    controller.configure({
      enteringAnimationSettings: { skip: true },
      onTravelStatusChange: (status) => statuses.push(status),
      swipe: false,
    });
    controller.open();

    assert.strictEqual(
      controller.staging,
      "open",
      "skipping the animation starts in the open staging state"
    );

    await animationFrames.settle();

    assert.true(controller.isOpen, "the sheet opens");
    assert.true(
      controller.isFront,
      "the sheet reaches the front without animation"
    );
    assert.strictEqual(
      controller.staging,
      "none",
      "skipped staging is cleared"
    );
    assert.deepEqual(
      statuses,
      ["idleInside"],
      "skipped entry only reports the open resting state"
    );
  });

  test("skipping entry waits for every marker even when they mount out of order", async function (assert) {
    const frames = stubAnimationFrames();
    const controller = createController();
    controller.configure({
      detents: ["25vh"],
      enteringAnimationSettings: { skip: true },
      exitingAnimationSettings: { skip: true },
      swipe: false,
    });
    stubLayout(controller);

    const first = document.createElement("div");
    const second = document.createElement("div");
    fixture().append(first, second);

    controller.open();
    controller.registerDetentMarker(second, 1);
    await frames.settle();
    assert.true(controller.isOpening, "the first marker has not mounted yet");

    controller.registerDetentMarker(first, 0);
    await frames.settle();
    assert.true(controller.isOpen);
    assert.strictEqual(controller.activeDetent, 1);
    controller.close();
    assert.true(controller.isClosedPending, "the open sheet can be dismissed");
  });

  test.each(
    "opens at the nearest available detent",
    {
      "after a controlled detent disappears": { activeDetent: 2 },
      "with the closed position as default": { defaultActiveDetent: 0 },
      "with a negative default": { defaultActiveDetent: -1 },
    },
    async function (assert, options) {
      const frames = stubAnimationFrames();
      const controller = createController();
      controller.configure({
        ...options,
        enteringAnimationSettings: { skip: true },
        swipe: false,
      });
      stubLayout(controller);
      controller.registerDetentMarker(fixture(), 0);

      controller.open();
      await frames.settle();

      assert.true(controller.isOpen);
      assert.strictEqual(controller.activeDetent, 1);
    }
  );

  test("animated opening publishes progress zero before starting travel", async function (assert) {
    const animationFrames = stubAnimationFrames();
    const calls = [];
    const controller = createController();

    controller.configure({
      onTravel: ({ progress, range }) =>
        calls.push(`travel:${progress}:${range.start}-${range.end}`),
      onTravelStart: () => calls.push("start"),
    });
    controller.registerTravelAnimation({
      callback: (progress) => calls.push(`animation:${progress}`),
    });
    sinon
      .stub(controller.stackingAdapter, "notifyBelowSheets")
      .callsFake((progress) => calls.push(`below:${progress}`));

    controller.open();
    await settled();

    assert.deepEqual(
      calls,
      ["start", "travel:0:0-0", "animation:0", "below:0"],
      "the full zero-progress callback runs before the opening frame"
    );

    const travel = sinon.stub(controller.animationTravel, "animateToDetent");
    controller.dimensions = stubLayout(controller);
    await animationFrames.settle();

    assert.false(
      travel.lastCall.args[1].runOnTravelStart,
      "opening travel suppresses a duplicate onTravelStart"
    );

    controller.cleanup();
  });

  test("travel status follows the open, step, and close lifecycle", async function (assert) {
    const frames = stubAnimationFrames();
    const statuses = [];
    const controller = createController();

    controller.configure({
      detents: ["50vh"],
      enteringAnimationSettings: { skip: false },
      exitingAnimationSettings: { skip: false },
      onTravelStatusChange: (status) => statuses.push(status),
    });
    controller.open();
    await frames.settle();
    controller.setSegment([1, 1]);
    controller.finishOpening();
    await frames.settle();
    controller.stepToDetent(2);
    await frames.settle();
    controller.close();
    await frames.settle();
    controller.unmount();

    assert.deepEqual(
      statuses,
      [
        "entering",
        "idleInside",
        "stepping",
        "idleInside",
        "exiting",
        "idleOutside",
      ],
      "each transition ends with its corresponding idle status"
    );
  });

  module("manual scrolling", function () {
    test("programmatic scroll refreshes the end debounce without starting manual state", function (assert) {
      const controller = openController();
      controller.scrollContainer = {};
      controller.dimensions = { progressValueAtDetents: [] };
      const scheduleScrollEnd = sinon.stub(
        controller.timeoutManager,
        "schedule"
      );

      controller.markProgrammaticScroll();
      controller.handleScrollStateChange();

      assert.false(
        controller.gestures.isScrolling,
        "the sentinel suppresses a manual scroll start"
      );
      assert.false(
        controller.gestures.isSwiping,
        "the sentinel suppresses a manual swipe start"
      );
      assert.true(
        scheduleScrollEnd.calledOnce,
        "the latest scroll event still owns the end debounce"
      );
      assert.strictEqual(
        scheduleScrollEnd.firstCall.args[0],
        "scrollEnd",
        "the scroll-end task is replaced"
      );
      assert.strictEqual(
        scheduleScrollEnd.firstCall.args[2],
        200,
        "the native scroll quiet period is preserved"
      );
    });

    test("scroll events remain active while a detent step is staged", async function (assert) {
      const frames = stubAnimationFrames();
      const controller = openSteppableController();
      await frames.settle();
      controller.scrollContainer = {};
      controller.dimensions = sheetDimensions([25, 50, 100]);
      controller.stepToDetent(2);
      assert.true(controller.isStepping, "a step is pending before paint");

      controller.handleScrollStateChange();

      assert.true(
        controller.gestures.isScrolling,
        "the sheet receives the scroll event"
      );
      assert.true(
        controller.gestures.isSwiping,
        "manual swipe state is not gated by staging"
      );
      assert.true(
        controller.gestures.isMoving,
        "manual move state is not gated by staging"
      );
    });

    test("native scroll progress travels before swipe-out", function (assert) {
      const controller = createController();
      const travelProgress = [];

      controller.configure({
        onTravel: ({ progress }) => travelProgress.push(progress),
      });
      openController(controller);
      controller.scrollContainer = { scrollTop: 110 };
      controller.dimensions = {
        ...scrollDimensions([0, 1]),
        content: { travelAxis: { unitless: 100 } },
        scroll: { travelAxis: { unitless: 200 } },
        snapOutAccelerator: { travelAxis: { unitless: 10 } },
      };
      sinon.stub(controller.timeoutManager, "schedule");

      controller.handleScrollStateChange();
      controller.processScrollFrame();
      controller.scrollContainer.scrollTop = 60;
      controller.handleScrollStateChange();
      controller.processScrollFrame();

      assert.deepEqual(
        travelProgress,
        [1, 0.5],
        "native scroll positions publish their travel progress"
      );
      assert.true(
        controller.isOpen,
        "pre-threshold scrolling leaves swipe-out to the intersection observer"
      );
    });

    test("scroll end resolves from the last processed progress", function (assert) {
      const controller = openController();
      setupScroll(controller);
      controller.lastProcessedProgress = 0.5;
      const calculateProgress = sinon
        .stub(controller.scrollProgressCalculator, "calculateProgress")
        .returns({ clampedProgress: 0.8 });

      const finishScroll = startScrollWithDeferredEnd(controller);
      finishScroll();

      assert.false(
        calculateProgress.called,
        "the end handler does not take a second unsmoothed sample"
      );
      assert.false(
        controller.gestures.isScrolling,
        "the processed detent progress ends scrolling"
      );
      assert.false(
        controller.gestures.isSwiping,
        "the matching processed progress ends the swipe"
      );
      assert.false(
        controller.gestures.isMoving,
        "the quiet period always ends movement"
      );
    });

    test("manual progress reaches the remaining outlets when the first unregisters", function (assert) {
      const calls = [];
      const tweens = [];
      const controller = createController();

      controller.dimensions = scrollDimensions([0, 0.5, 1]);
      controller.configure({
        onTravel: () => calls.push("travel"),
      });
      const releaseFirst = controller.registerTravelAnimation({
        callback(_progress, tween) {
          calls.push("outlet:first");
          tweens.push(tween);
          releaseFirst();
        },
      });
      controller.registerTravelAnimation({
        callback(_progress, tween) {
          calls.push("outlet:second");
          tweens.push(tween);
        },
      });
      sinon
        .stub(controller.stackingAdapter, "notifyBelowSheets")
        .callsFake(() => calls.push("below"));
      sinon
        .stub(controller.scrollProgressCalculator, "calculateProgress")
        .returns({ clampedProgress: 0.75 });
      openController(controller);
      controller.scrollContainer = document.createElement("div");
      controller.handleScrollStateChange();

      controller.processScrollFrame();

      assert.deepEqual(
        calls,
        ["travel", "outlet:first", "outlet:second", "below"],
        "public travel runs before this sheet and sheets below"
      );
      assert.strictEqual(
        typeof tweens[0],
        "function",
        "outlets receive a tween"
      );
      assert.strictEqual(
        tweens[1],
        tweens[0],
        "all outlets share the frame's tween function"
      );
    });

    test("WebKit small-spacer progress uses the directional correction only", function (assert) {
      const transforms = {
        bottom: "translateY(-2px)",
        horizontal: "translateX(-2px)",
        left: "translateX(2px)",
        right: "translateX(-2px)",
        top: "translateY(2px)",
        vertical: "translateY(-2px)",
      };

      sinon.stub(Controller.prototype, "webkitSmallSpacerMode").get(() => true);

      for (const [track, expectedTransform] of Object.entries(transforms)) {
        const callbacks = [];
        const controller = createController();

        controller.tracks = track;
        controller.contentWrapper = document.createElement("div");
        controller.dimensions = scrollDimensions([0, 1]);
        controller.configure({
          onTravel: () => callbacks.push("travel"),
        });
        controller.registerTravelAnimation({
          callback: () => callbacks.push("outlet"),
        });
        sinon
          .stub(controller.stackingAdapter, "notifyBelowSheets")
          .callsFake(() => callbacks.push("below"));
        const calculateProgress = sinon
          .stub(controller.scrollProgressCalculator, "calculateProgress")
          .returns({ clampedProgress: 0.5 });
        openController(controller);
        controller.scrollContainer = document.createElement("div");
        controller.handleScrollStateChange();

        controller.processScrollFrame();

        assert.strictEqual(
          controller.contentWrapper.style.transform,
          expectedTransform,
          `${track} uses its exact small-spacer correction`
        );
        assert.deepEqual(
          callbacks,
          [],
          `${track} suppresses the normal travel callback pipeline`
        );

        calculateProgress.returns({ clampedProgress: 0 });
        controller.processScrollFrame();

        assert.strictEqual(
          controller.contentWrapper.style.transform,
          "",
          `${track} removes the correction at progress zero`
        );
      }
    });

    test("WebKit small-spacer correction is restored on mode exit and cleanup", function (assert) {
      let smallSpacerMode = true;
      const controller = createController();
      const wrapper = document.createElement("div");
      wrapper.style.setProperty("transform", "scale(0.9)", "important");

      sinon
        .stub(controller, "webkitSmallSpacerMode")
        .get(() => smallSpacerMode);
      controller.contentWrapper = wrapper;
      controller.dimensions = scrollDimensions([0, 1]);
      sinon
        .stub(controller.scrollProgressCalculator, "calculateProgress")
        .returns({ clampedProgress: 0.5 });
      openController(controller);
      controller.scrollContainer = document.createElement("div");
      controller.handleScrollStateChange();

      controller.processScrollFrame();
      assert.strictEqual(
        wrapper.style.transform,
        "translateY(-2px)",
        "small-spacer mode owns the correction"
      );

      smallSpacerMode = false;
      controller.processScrollFrame();
      assert.strictEqual(
        wrapper.style.transform,
        "scale(0.9)",
        "leaving the mode restores the original transform"
      );
      assert.strictEqual(
        wrapper.style.getPropertyPriority("transform"),
        "important",
        "the original priority is restored"
      );

      smallSpacerMode = true;
      controller.lastProcessedProgress = null;
      controller.processScrollFrame();
      assert.strictEqual(
        wrapper.style.transform,
        "translateY(-2px)",
        "the correction is active again"
      );
      wrapper.style.transform = "scale(0.8)";
      controller.cleanup();

      assert.strictEqual(
        wrapper.style.transform,
        "scale(0.8)",
        "cleanup preserves a newer transform"
      );
    });

    test("scroll smoothing starts from processed progress or the segment end", function (assert) {
      for (const [previous, expected] of [
        [0.75, 0.65],
        [null, 0.8],
      ]) {
        const controller = openController();
        setupScroll(controller, [0, 0.4, 0.9]);
        controller.scrollContainer.scrollTop = 60;
        controller.currentSegment = [1, 2];
        controller.lastProcessedProgress = previous;

        controller.handleScrollStateChange();
        controller.processScrollFrame();

        assert.strictEqual(
          controller.lastProcessedProgress,
          expected,
          previous === null
            ? "a new gesture starts at the segment end"
            : "smoothing continues from the processed frame"
        );
      }
    });

    test("leaving open clears the pending scroll-end task", function (assert) {
      const controller = openController();
      controller.timeoutManager.scheduleNative("scrollEnd", () => {}, 10_000);

      assert.true(
        controller.timeoutManager.tasks.has("scrollEnd"),
        "the debounce is pending while open"
      );

      controller.handleSwipeOut();

      assert.false(
        controller.timeoutManager.tasks.has("scrollEnd"),
        "the open-state cleanup cancels the debounce"
      );
    });
  });

  test("steps wait for scroll-end paint and cannot overlap", async function (assert) {
    const frames = stubAnimationFrames();
    const controller = openSteppableController();
    await frames.settle();
    const travel = sinon.stub(controller.animationTravel, "animateToDetent");

    setupScroll(controller, [0, 0.25, 0.5, 1]);
    controller.lastProcessedProgress = 0.25;
    const finishScroll = startScrollWithDeferredEnd(controller);
    controller.stepToDetent(2);
    controller.stepToDetent(3);

    assert.false(controller.isStepping, "native scrolling defers the step");
    assert.false(
      travel.called,
      "no programmatic travel starts while scrolling"
    );

    finishScroll();
    assert.false(travel.called, "scroll end waits for paint");
    await frames.settle();

    assert.true(controller.isStepping, "the queued step starts");
    assert.true(
      travel.calledOnceWith(3),
      "only the latest queued request travels after paint"
    );

    controller.stepToDetent(2);
    await frames.settle();

    assert.strictEqual(
      travel.callCount,
      1,
      "an in-flight step cannot overlap a second travel"
    );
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

  test("reopening discards a pending step and the previous touch", async function (assert) {
    const frames = stubAnimationFrames();
    const controller = openSteppableController();
    await frames.settle();
    const changes = [];
    controller.configure({
      onActiveDetentChange: (detent) => changes.push(detent),
    });

    setupScroll(controller, [0, 0.25, 0.5, 1]);
    controller.handleTouchStart();
    controller.handleScrollStateChange();
    controller.stepToDetent(3);
    controller.handleSwipeOut();
    controller.open();

    assert.true(
      controller.shouldFlushView,
      "a rapid reopen requests a fresh view"
    );

    controller.mount();
    controller.setSegment([1, 1]);
    controller.finishOpening();
    await frames.settle();

    assert.false(
      controller.gestures.isTouching,
      "the dismissed gesture has ended"
    );
    assert.false(
      changes.includes(3),
      "the previous step cannot travel after reopening"
    );

    controller.stepToDetent(2);
    await frames.settle();
    assert.strictEqual(changes.at(-1), 2, "the new sheet accepts a step");
  });

  test("wheel scrolling corrects a newly stuck end immediately", function (assert) {
    const controller = createStuckCorrectionController();
    const correction = sinon.stub(
      controller.animationTravel,
      "stepToStuckPosition"
    );

    controller.handleScrollStateChange();
    controller.setSegment([1, 1]);

    assert.true(
      correction.calledOnceWithExactly("back"),
      "touch-ended wheel input does not wait for scroll-end debounce"
    );
  });

  async function setupTouchCorrection() {
    const frames = stubAnimationFrames();
    const controller = createStuckCorrectionController();
    const correction = sinon.stub(
      controller.animationTravel,
      "stepToStuckPosition"
    );

    await frames.settle();

    const clock = sinon.useFakeTimers({
      toFake: ["setTimeout", "clearTimeout"],
    });

    return { controller, correction, clock, frames };
  }

  test("touch scrolling corrects a stuck end after 80ms and a frame", async function (assert) {
    const { controller, correction, clock, frames } =
      await setupTouchCorrection();

    controller.handleTouchStart();
    controller.handleScrollStateChange();
    controller.setSegment([1, 1]);

    assert.false(
      correction.called,
      "correction waits while the touch remains active"
    );

    controller.handleTouchEnd();
    clock.tick(79);
    assert.strictEqual(frames.size, 0, "the full delay must elapse");
    clock.tick(1);
    assert.false(correction.called, "the timeout preserves the frame boundary");
    assert.strictEqual(frames.size, 1, "one correction frame is pending");

    frames.flush();

    assert.true(
      correction.calledOnceWithExactly("back"),
      "the current stuck end is corrected on the next frame"
    );
  });

  test("reaching an edge after touchend corrects the position only once", async function (assert) {
    const { controller, correction, clock, frames } =
      await setupTouchCorrection();
    controller.handleTouchStart();
    controller.handleScrollStateChange();
    controller.handleTouchEnd();

    controller.setSegment([1, 1]);
    assert.true(
      correction.calledOnceWithExactly("back"),
      "the edge is corrected immediately"
    );

    clock.tick(80);
    frames.flush();
    assert.strictEqual(
      correction.callCount,
      1,
      "touchend does not repeat the correction"
    );
  });

  test("a tap skips correction and a new touch cancels a pending correction", async function (assert) {
    const { controller, correction, clock, frames } =
      await setupTouchCorrection();

    controller.handleTouchStart();
    controller.setSegment([1, 1]);
    controller.handleTouchEnd();
    clock.tick(80);

    assert.strictEqual(frames.size, 0, "a tap schedules no frame");
    assert.false(correction.called, "a tap performs no correction");

    controller.handleTouchStart();
    controller.handleScrollStateChange();
    controller.handleTouchEnd();
    clock.tick(80);

    assert.strictEqual(frames.size, 1, "scrolling schedules a correction");

    controller.handleTouchStart();
    assert.strictEqual(frames.size, 0, "a new touch cancels the frame");
    controller.handleTouchEnd();
    clock.tick(80);
    assert.strictEqual(frames.size, 1, "the edge still needs correction");

    controller.cleanup();

    assert.strictEqual(
      frames.size,
      0,
      "controller cleanup cancels the pending correction"
    );
    frames.flush();
    assert.false(correction.called, "the cancelled frame cannot travel");
  });

  test("stuck correction applies the overflow workaround only on WebKit", function (assert) {
    let isWebKit = false;
    const controller = createStuckCorrectionController();
    const travel = sinon.stub(
      controller.animationTravel,
      "stepToStuckPosition"
    );
    const hideOverflow = sinon.stub(
      controller.domAttributes,
      "temporarilyHideOverflow"
    );

    sinon.stub(capabilities, "isWebKit").get(() => isWebKit);

    controller.setSegment([1, 1]);
    assert.false(hideOverflow.called, "other engines retain native overflow");

    isWebKit = true;
    controller.setSegment([2, 2]);

    assert.true(
      travel.calledTwice,
      "both engines perform the silent position correction"
    );
    assert.true(
      hideOverflow.calledOnce,
      "only WebKit receives the temporary overflow workaround"
    );
  });

  test("exiting skip runs immediate close effects exactly once", async function (assert) {
    const animationFrames = stubAnimationFrames();
    const calls = [];
    const controller = createController();

    controller.configure({
      enteringAnimationSettings: { skip: true },
      exitingAnimationSettings: { skip: true },
      onTravel: ({ progress, range }) =>
        calls.push(`travel:${progress}:${range.start}-${range.end}`),
      onTravelEnd: () => calls.push("end"),
      onTravelStart: () => calls.push("start"),
      swipe: false,
    });
    controller.registerTravelAnimation({
      callback: (progress) => calls.push(`animation:${progress}`),
    });
    sinon.stub(controller, "belowSheetsInStack").get(() => [
      {
        aggregatedStackingCallback: (progress) =>
          calls.push(`below:${progress}`),
      },
    ]);
    sinon
      .stub(controller.stackingAdapter, "updateTravelProgress")
      .callsFake((progress) => calls.push(`stack:${progress}`));
    const release = sinon.spy(controller.stackingAdapter, "finishClosing");

    controller.open();
    await animationFrames.settle();
    calls.length = 0;
    controller.setSegment([1, 1]);
    controller.contentWrapper = document.createElement("div");
    controller.scrollContainer = document.createElement("div");
    controller.view = document.createElement("div");
    controller.dimensions = sheetDimensions();

    controller.close();

    assert.true(
      controller.isClosedPending,
      "the sheet bypasses the closing animation state"
    );
    assert.false(
      controller.isFront,
      "the dismissed sheet no longer covers its parent"
    );
    assert.deepEqual(
      calls,
      ["start", "travel:0:0-0", "animation:0", "below:0", "end", "stack:0"],
      "travel ends before the final stack progress update"
    );
    assert.true(release.calledOnce, "the parent is uncovered once");
  });

  test("reduced motion skips both opening and closing lifecycles", async function (assert) {
    const animationFrames = stubAnimationFrames();
    sinon.stub(window, "matchMedia").callsFake((query) => ({
      matches: query === "(prefers-reduced-motion: reduce)",
    }));
    const controller = createController();

    controller.configure({ swipe: false });

    controller.open();
    assert.strictEqual(
      controller.staging,
      "open",
      "reduced motion skips the entering animation"
    );
    await animationFrames.settle();

    assert.true(controller.isOpen, "reduced-motion opening reaches open");

    controller.setSegment([1, 1]);
    controller.close();

    assert.true(
      controller.isClosedPending,
      "reduced-motion closing reaches pending without animation"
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

  test("cleanup during dismissal stops an instant exit", function (assert) {
    const controller = openSteppableController();
    const animate = sinon.spy(controller.animationTravel, "animateToDetent");
    const onTravelStatusChange = sinon.spy();
    controller.configure({
      exitingAnimationSettings: { skip: true },
      onActiveDetentChange: () => controller.cleanup(),
      onTravelStatusChange,
    });

    controller.close();
    assert.true(controller.isDestroyed);
    assert.false(animate.called);
    assert.false(onTravelStatusChange.called);
  });

  test("cleanup while resetting the travel range cancels a remount", async function (assert) {
    const controller = openSteppableController();
    await Promise.resolve();
    controller.handleSwipeOut();
    controller.configure({ onTravelRangeChange: () => controller.cleanup() });

    controller.open();
    controller.mount();

    assert.true(controller.isDestroyed);
    assert.false(controller.shouldRenderView);
  });

  test("cleanup during a range change stops the pending detent notification", async function (assert) {
    const controller = openController();
    const onActiveDetentChange = sinon.spy();
    controller.configure({
      onTravelRangeChange: () => controller.cleanup(),
      onActiveDetentChange,
    });

    controller.setSegment([1, 1]);
    await Promise.resolve();
    assert.true(controller.isDestroyed);
    assert.false(onActiveDetentChange.called);
  });

  test("cleanup during opening stops the initial progress notification", async function (assert) {
    const frames = stubAnimationFrames();
    const controller = createController();
    const onTravel = sinon.spy();
    controller.configure({
      enteringAnimationSettings: { skip: false },
      onTravelStart: () => controller.cleanup(),
      onTravel,
    });

    controller.open();
    await frames.settle();
    assert.true(controller.isDestroyed);
    assert.false(onTravel.called);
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

  test("manual travel updates stacked progress only once at its exact end", function (assert) {
    const controller = createController();
    const calls = [];
    openController(controller);
    controller.configure({
      onTravelStart: () => calls.push("start"),
      onTravelEnd: () => calls.push("end"),
    });
    sinon.spy(controller.stackingAdapter, "updateTravelProgress");
    setupScroll(controller);
    controller.currentSegment = [1, 1];

    const finishScroll = startScrollWithDeferredEnd(controller);
    for (const scrollTop of [55, 53, 50.1]) {
      controller.scrollContainer.scrollTop = scrollTop;
      controller.processScrollFrame();
    }

    assert.deepEqual(
      calls,
      ["start"],
      "manual frames do not repeat the travel-start callback"
    );

    assert.false(
      controller.stackingAdapter.updateTravelProgress.called,
      "intermediate frames do not publish resting progress"
    );
    finishScroll();

    assert.deepEqual(calls, ["start", "end"], "manual travel ends once");
    assert.true(
      controller.stackingAdapter.updateTravelProgress.calledOnceWithExactly(
        0.5
      ),
      "the stack receives the exact resting progress"
    );
    assert.strictEqual(
      controller.lastProcessedProgress,
      0.5,
      "the next gesture starts from the exact resting progress"
    );
  });

  test("swipe-out finalizes ongoing manual travel once", function (assert) {
    const controller = createController();
    const calls = [];

    controller.configure({
      onTravelStart: () => calls.push("start"),
      onTravelEnd: () => calls.push("end"),
      swipe: false,
    });
    openController(controller);
    setupScroll(controller);
    controller.currentSegment = [1, 1];
    controller.stackingAdapter.updateTravelProgress = (progress) =>
      calls.push(`registry:${progress}`);

    const finishScroll = startScrollWithDeferredEnd(controller);
    controller.handleSwipeOut();
    finishScroll();

    assert.deepEqual(
      calls,
      ["start", "end", "registry:0.5"],
      "leaving open ends the discarded swipe state without duplicate finalization"
    );
  });

  test("leaving open cleans up swipe-out observation", function (assert) {
    const controller = createController();
    let cleanupCount = 0;

    controller.configure({ swipe: false });
    openController(controller);
    controller.cleanupIntersectionObserver = () => cleanupCount++;
    const { gestures } = controller;
    setupScroll(controller, [0, 1]);
    controller.handleScrollStateChange();

    controller.handleSwipeOut();

    assert.strictEqual(
      cleanupCount,
      1,
      "the open-state exit releases its observer and wheel listeners"
    );
    assert.false(gestures.isSwiping, "dismissal ends the active swipe");
  });

  test("controlled dismiss waits for presentation synchronization", function (assert) {
    const controller = createController();
    const presentedChanges = [];

    controller.configure({ swipe: false });
    openController(controller);
    controller.currentSegment = [1, 1];
    controller.rootComponent = {
      dismiss() {
        presentedChanges.push(false);
      },
    };

    controller.requestDismiss();

    assert.deepEqual(
      presentedChanges,
      [false],
      "the controlled Root receives the dismissal"
    );
    assert.true(
      controller.isOpen,
      "the open lifecycle waits for the presented value to synchronize"
    );
  });

  test("focus inside uses a View-wide behavior event", function (assert) {
    const controller = createController();
    const view = document.createElement("div");
    const nativeEvent = { target: view };
    let behaviorEvent;

    controller.view = view;
    controller.scrollContainer = document.createElement("div");
    controller.onFocusInside = (event) => {
      behaviorEvent = event;
      event.changeDefault({ handled: true });
    };

    controller.handleFocus(nativeEvent);

    assert.strictEqual(
      behaviorEvent.nativeEvent,
      nativeEvent,
      "the behavior event exposes the native focus event"
    );
    assert.true(
      behaviorEvent.handled,
      "changeDefault updates the behavior event"
    );
  });

  test("autofocus skips a nested scroll container", function (assert) {
    const controller = createController();
    const view = document.createElement("div");
    const scrollContainer = document.createElement("div");
    const button = document.createElement("button");

    scrollContainer.dataset.dScroll = "scroll-container";
    scrollContainer.tabIndex = 0;
    button.type = "button";
    sinon.stub(scrollContainer, "getClientRects").returns([{}]);
    sinon.stub(button, "getClientRects").returns([{}]);
    view.append(scrollContainer, button);
    controller.view = view;

    assert.strictEqual(
      controller.focusManagement.findAutoFocusTarget(),
      button,
      "the first actionable control wins over the scroll region"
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

  test("a rejected controlled close restores presented state", function (assert) {
    const controller = createController();
    const presentedChanges = [];

    controller.configure({ swipe: false });
    openController(controller);
    controller.rootComponent = {
      effectivePresented: false,
      present() {
        presentedChanges.push(true);
      },
    };

    controller.close();
    controller.close();

    assert.deepEqual(
      presentedChanges,
      [true, true],
      "each rejected close reconciles the controlled Root once"
    );
    assert.true(
      controller.isOpen,
      "the sheet remains open at a non-closeable boundary"
    );
  });

  test("defaults only undefined view options", function (assert) {
    const controller = createController();

    assert.strictEqual(
      controller.role,
      undefined,
      "the primitive sheet has no implicit role"
    );

    const nullableOptions = {
      inertOutside: null,
      nativeFocusScrollPrevention: null,
      role: null,
      snapOutAcceleration: null,
      snapToEndDetentsAcceleration: null,
      swipe: null,
      swipeDismissal: null,
      swipeOvershoot: null,
      swipeTrap: null,
    };

    controller.configure(nullableOptions);

    for (const [option, value] of Object.entries(nullableOptions)) {
      assert.strictEqual(
        controller[option],
        value,
        `${option} preserves an explicit null`
      );
    }

    controller.configure(
      Object.fromEntries(Object.keys(nullableOptions).map((option) => [option]))
    );

    for (const option of Object.keys(nullableOptions)) {
      assert.strictEqual(
        controller[option],
        Controller.OPTION_DEFAULTS[option],
        `${option} restores its default for undefined`
      );
    }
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

  test("resolves swipe trap defaults by travel axis", function (assert) {
    sinon.stub(capabilities, "isAppleMobile").value(false);
    sinon.stub(capabilities, "isAndroidChromiumBrowser").get(() => false);
    const controller = createController();

    assert.strictEqual(
      controller.resolvedSwipeTrap,
      "vertical",
      "the default track is vertical"
    );
    controller.configure({ tracks: "right" });
    for (const [swipeTrap, expected] of [
      [null, "horizontal"],
      [{ x: false, y: true }, "vertical"],
      [true, "both"],
      [false, "none"],
    ]) {
      controller.configure({ swipeTrap });
      assert.strictEqual(
        controller.resolvedSwipeTrap,
        expected,
        `swipeTrap=${JSON.stringify(swipeTrap)} on the right track`
      );
    }
  });

  test("Android Chromium disables the default vertical trap", function (assert) {
    sinon.stub(capabilities, "isAndroidChromiumBrowser").get(() => true);
    sinon.stub(capabilities, "isAppleMobile").value(false);
    const controller = createController();
    controller.configure({ swipeTrap: undefined, tracks: "bottom" });
    assert.strictEqual(
      controller.resolvedSwipeTrap,
      "none",
      "vertical scrolling stays native"
    );
  });

  test("inert Apple sheets avoid duplicating an ancestor's vertical trap", function (assert) {
    sinon.stub(capabilities, "isAppleMobile").value(true);
    sinon.stub(capabilities, "isAndroidChromiumBrowser").get(() => false);
    const controller = createController();
    controller.configure({ inertOutside: true, swipeTrap: false });
    assert.strictEqual(
      controller.resolvedSwipeTrap,
      "vertical",
      "an inert Apple sheet forces the vertical trap"
    );

    controller.configure({
      sheetRegistry: {
        findContainingSheet() {
          return { resolvedSwipeTrap: "vertical" };
        },
      },
    });
    assert.strictEqual(
      controller.resolvedSwipeTrap,
      "none",
      "an ancestor Y-axis trap suppresses the nested Apple fallback"
    );
  });

  test("reapplies dynamic inertOutside changes while presented", function (assert) {
    const updateInertOutside = sinon.spy();
    const controller = createController();

    controller.configure({
      inertOutside: false,
      sheetRegistry: { updateInertOutside },
    });
    assert.false(
      updateInertOutside.called,
      "configuration does not register an unpresented sheet"
    );

    openController(controller);
    updateInertOutside.resetHistory();
    controller.configure({ inertOutside: true });

    assert.true(
      updateInertOutside.calledOnceWithExactly(controller, true),
      "the active layer is updated when inertOutside changes"
    );

    controller.configure({ inertOutside: true });
    assert.strictEqual(
      updateInertOutside.callCount,
      1,
      "an unchanged value does not recalculate the layer"
    );
  });
});
