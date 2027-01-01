import { module, test } from "qunit";
import sinon from "sinon";
import Controller from "discourse/float-kit/components/d-sheet/controller";
import { capabilities } from "discourse/services/capabilities";
import {
  sheetDimensions,
  stubAnimationFrames,
} from "discourse/tests/helpers/d-sheet-animation";
import { setupSheetControllerTest } from "discourse/tests/helpers/d-sheet-controller";

module(
  "Unit | FloatKit | d-sheet controller | manual scrolling",
  function (hooks) {
    const { createController, openController, openSteppableController } =
      setupSheetControllerTest(hooks);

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
      controller.scrollContainer = {
        scrollTop: 0,
        style: document.createElement("div").style,
      };
      controller.dimensions = {
        ...sheetDimensions([100]),
        ...scrollDimensions(progress),
        snapOutAccelerator: { travelAxis: { unitless: 0 } },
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
        view: { travelAxis: { unitless: 200 } },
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
      assert.false(
        correction.called,
        "the timeout preserves the frame boundary"
      );
      assert.strictEqual(frames.size, 1, "one correction frame is pending");

      frames.flush();

      assert.true(
        correction.calledOnceWithExactly("back"),
        "the current stuck end is corrected on the next frame"
      );
    });

    test("edge correction waits for the last touch inside the sheet", async function (assert) {
      const { controller, correction, clock, frames } =
        await setupTouchCorrection();
      const inside = document.createElement("div");
      const outside = document.createElement("div");
      controller.scrollContainer = document.createElement("div");
      controller.scrollContainer.append(inside);
      controller.handleTouchStart();
      controller.handleTouchStart();
      controller.handleScrollStateChange();
      controller.setSegment([1, 1]);

      controller.handleTouchEnd({
        touches: [{ target: inside }, { target: outside }],
      });
      clock.tick(80);
      frames.flush();
      assert.false(correction.called, "one finger is still dragging the sheet");

      controller.handleTouchEnd({ touches: [{ target: outside }] });
      clock.tick(80);
      frames.flush();
      assert.true(
        correction.calledOnceWithExactly("back"),
        "an unrelated touch outside the sheet cannot keep the gesture open"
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
      controller.configure({ swipe: false });
      openController(controller);
      const cleanup = sinon.spy(
        controller.observerManager,
        "cleanupIntersectionObserver"
      );
      const { gestures } = controller;
      setupScroll(controller, [0, 1]);
      controller.handleScrollStateChange();

      controller.handleSwipeOut();

      assert.true(
        cleanup.calledOnce,
        "the open-state exit releases its observer and wheel listeners"
      );
      assert.false(gestures.isSwiping, "dismissal ends the active swipe");
    });
  }
);
