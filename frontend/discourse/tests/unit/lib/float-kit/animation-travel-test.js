import { module, test } from "qunit";
import sinon from "sinon";
import AnimationTravel from "discourse/float-kit/components/d-sheet/animation-travel";
import Controller from "discourse/float-kit/components/d-sheet/controller";
import DimensionCalculator from "discourse/float-kit/components/d-sheet/dimensions-calculator";
import {
  sheetDimensions,
  stubAnimationFrames,
} from "discourse/tests/helpers/d-sheet-animation";

function openAtDetent(controller, detent) {
  controller.open();
  controller.setSegment([detent, detent]);
  controller.finishOpening();
}

function prepareController({ tracks, animationSettings, settingsKey }, calls) {
  const controller = new Controller();
  const scrollContainer = {
    style: document.createElement("div").style,
    scrollHeight: 10000,
    scrollLeft: 0,
    scrollTop: 0,
    scrollWidth: 10000,
    scrollTo(left, top) {
      calls.push(["scroll", left, top]);
      this.scrollLeft = left;
      this.scrollTop = top;
    },
  };

  controller.tracks = tracks;
  controller.contentPlacement = tracks;
  controller[settingsKey] = animationSettings;
  controller.view = document.createElement("div");
  controller.content = document.createElement("div");
  controller.scrollContainer = scrollContainer;
  controller.detentMarkers[0] = { isConnected: true };

  sinon
    .stub(DimensionCalculator.prototype, "calculateDimensions")
    .callsFake((track) => {
      calls.push(["measure", track]);
      return sheetDimensions();
    });

  controller.recalculateDimensionsFromResize();
  controller.targetDetent = 1;
  calls.length = 0;

  return { controller, scrollContainer };
}

module("Unit | Lib | float-kit | animation-travel", function (hooks) {
  hooks.afterEach(function () {
    sinon.restore();
  });

  test("idle animation track updates do not invalidate dimensions", function (assert) {
    const calls = [];
    const { controller } = prepareController(
      {
        animationSettings: null,
        settingsKey: "enteringAnimationSettings",
        tracks: "bottom",
      },
      calls
    );
    const initialDimensions = controller.dimensions;

    controller.configure({
      enteringAnimationSettings: { track: "top" },
    });

    assert.strictEqual(
      controller.dimensions,
      initialDimensions,
      "an unchanged effective track keeps its measured dimensions"
    );
    assert.strictEqual(
      controller.tracks,
      "bottom",
      "the animation edge is not promoted outside staging"
    );

    controller.cleanup();
  });

  test("an opposite entering track is rendered and measured before travel", function (assert) {
    const calls = [];
    const { controller, scrollContainer } = prepareController(
      {
        animationSettings: { track: "top" },
        settingsKey: "enteringAnimationSettings",
        tracks: "bottom",
      },
      calls
    );

    controller.contentWrapper = document.createElement("div");
    controller.open();
    sinon.stub(controller, "resetViewStyles");
    sinon.stub(controller.domAttributes, "setHidden");
    sinon
      .stub(controller.animationTravel, "animateToDetent")
      .callsFake((detent) => calls.push(["travel", detent]));

    controller.startOpeningAnimation();

    assert.strictEqual(
      controller.tracks,
      "vertical",
      "the staged layout exposes both vertical tracks"
    );
    assert.deepEqual(
      calls,
      [
        ["measure", "vertical"],
        ["travel", 1],
      ],
      "the promoted layout is measured before entering travel"
    );
    assert.strictEqual(
      scrollContainer.scrollTop,
      scrollContainer.scrollHeight,
      "the sheet is staged on the configured top edge"
    );

    controller.cleanup();
  });

  test("an opposite exiting track uses two-sided travel and restores the base track", async function (assert) {
    const frames = stubAnimationFrames();
    const calls = [];
    const { controller, scrollContainer } = prepareController(
      {
        animationSettings: {
          skip: false,
          track: "left",
          duration: 0,
          easing: "linear",
        },
        settingsKey: "exitingAnimationSettings",
        tracks: "right",
      },
      calls
    );

    controller.contentWrapper = document.createElement("div");
    controller.swipe = false;
    openAtDetent(controller, 1);
    await frames.settle();
    calls.length = 0;
    sinon.stub(controller.domAttributes, "disableScrollSnap");
    controller.onTravelEnd = () => calls.push(["end"]);
    sinon
      .stub(controller.stackingAdapter, "updateTravelProgress")
      .callsFake((progress) => calls.push(["stack", progress]));

    controller.close();
    await frames.settle();

    assert.deepEqual(
      calls,
      [["measure", "horizontal"], ["scroll", 10000, 0], ["end"], ["stack", 0]],
      "travel ends publicly before the final stacking update"
    );
    assert.strictEqual(
      scrollContainer.scrollLeft,
      10000,
      "the opposite closed position uses the two-sided scroll range"
    );
    assert.strictEqual(
      controller.tracks,
      "right",
      "the configured track is restored when staging ends"
    );

    controller.cleanup();
  });

  test("stepping uses the base track", function (assert) {
    const controller = new Controller();
    const scrollContainer = {
      scrollLeft: 0,
      scrollTop: 0,
      scrollTo(left, top) {
        this.scrollLeft = left;
        this.scrollTop = top;
      },
    };

    openAtDetent(controller, 1);
    controller.tracks = "bottom";
    controller.contentPlacement = "bottom";
    controller.enteringAnimationSettings = { track: "top" };
    controller.steppingAnimationSettings = { track: "top" };
    controller.view = document.createElement("div");
    controller.contentWrapper = document.createElement("div");
    controller.scrollContainer = scrollContainer;
    controller.dimensions = sheetDimensions([30, 60]);

    controller.animationTravel.animateToDetent(2, {
      animationConfig: { skip: true },
    });

    assert.strictEqual(
      scrollContainer.scrollTop,
      10000,
      "the stepping animation ignores animation tracks and travels on the bottom track"
    );

    controller.cleanup();
  });

  test("resize travel uses the snap-back accelerator", function (assert) {
    const controller = new Controller();
    const resizedDimensions = sheetDimensions([30, 60]);
    resizedDimensions.snapOutAccelerator.travelAxis.unitless = 70;
    const scrollContainer = {
      scrollLeft: 0,
      scrollTop: 0,
      scrollTo(left, top) {
        this.scrollLeft = left;
        this.scrollTop = top;
      },
    };

    controller.configure({
      swipeOvershoot: false,
      snapToEndDetentsAcceleration: "auto",
      tracks: "top",
    });
    controller.contentPlacement = "top";
    controller.view = document.createElement("div");
    controller.contentWrapper = document.createElement("div");
    controller.scrollContainer = scrollContainer;
    controller.dimensions = resizedDimensions;

    controller.animationTravel.recalculateAndTravel(1);

    assert.strictEqual(
      scrollContainer.scrollTop,
      40,
      "the resting position includes 10px of snap-back padding"
    );

    controller.cleanup();
  });

  test("travel uses the controller's current dismissal constraint", function (assert) {
    const scrollContainer = {
      scrollLeft: 0,
      scrollTop: 0,
      scrollTo(left, top) {
        this.scrollLeft = left;
        this.scrollTop = top;
      },
    };
    const controller = {
      belowSheetsInStack: [],
      contentPlacement: "bottom",
      contentWrapper: document.createElement("div"),
      dimensions: sheetDimensions([30, 60, 90]),
      isDestroyed: false,
      isDestroying: false,
      markProgrammaticScroll() {},
      scrollContainer,
      setSegment() {},
      snapToEndDetentsAcceleration: "auto",
      swipeOutDisabledWithDetent: true,
      tracks: "bottom",
      travelAnimations: [],
      view: document.createElement("div"),
    };

    new AnimationTravel(controller).recalculateAndTravel(2);

    assert.strictEqual(
      scrollContainer.scrollTop,
      30,
      "the resting detent excludes the first detent's swipe-out range"
    );
  });

  test("unrecognized exiting easing uses the exiting fallback", function (assert) {
    const animationFrames = stubAnimationFrames();
    const animationOptions = [];
    const animationListeners = new Map();
    const controller = new Controller();

    openAtDetent(controller, 1);
    controller.view = document.createElement("div");
    controller.contentWrapper = document.createElement("div");
    controller.scrollContainer = {
      scrollLeft: 0,
      scrollTop: 0,
      scrollTo() {},
    };
    controller.dimensions = sheetDimensions();
    controller.exitingAnimationSettings = {
      duration: 5,
      easing: "cubic-bezier(0, 0, 1, 1)",
    };
    controller.view.getBoundingClientRect = () => ({ left: 0, top: 0 });
    controller.contentWrapper.getBoundingClientRect = () => ({
      left: 0,
      top: 0,
    });
    controller.contentWrapper.animate = (_keyframes, options) => {
      animationOptions.push(options);
      return {
        addEventListener(type, callback) {
          animationListeners.set(type, callback);
        },
        cancel() {
          animationListeners.get("cancel")?.();
        },
        removeEventListener(type, callback) {
          if (animationListeners.get(type) === callback) {
            animationListeners.delete(type);
          }
        },
      };
    };

    controller.animationTravel.animateToDetent(0);
    animationFrames.flush();
    animationFrames.flush(1);

    assert.strictEqual(
      animationOptions[0].duration,
      322,
      "the exiting spring defaults replace an unrecognized easing"
    );

    controller.cleanup();
  });

  test("stuck correction travels without public callbacks or outlet animations", function (assert) {
    const calls = [];
    const controller = new Controller();
    const scrollContainer = {
      scrollLeft: 0,
      scrollTop: 0,
      scrollTo(left, top) {
        this.scrollLeft = left;
        this.scrollTop = top;
      },
    };

    openAtDetent(controller, 2);
    controller.tracks = "top";
    controller.contentPlacement = "top";
    controller.view = document.createElement("div");
    controller.contentWrapper = document.createElement("div");
    controller.scrollContainer = scrollContainer;
    controller.dimensions = sheetDimensions([30, 60]);
    controller.onTravelStart = () => calls.push("start");
    controller.onTravel = () => calls.push("travel");
    controller.onTravelEnd = () => calls.push("end");
    controller.travelAnimations.push({
      callback: () => calls.push("outlet"),
    });
    sinon
      .stub(controller, "belowSheetsInStack")
      .get(() => [{ aggregatedStackingCallback: () => calls.push("stack") }]);

    controller.animationTravel.stepToStuckPosition("back");

    assert.strictEqual(
      scrollContainer.scrollTop,
      30,
      "the position is corrected"
    );
    assert.deepEqual(
      calls,
      [],
      "correction is silent for public, outlet, and stacking callbacks"
    );

    controller.cleanup();
  });

  test("travel state advances before the public end callback", function (assert) {
    const calls = [];
    const controller = new Controller();
    controller.contentWrapper = document.createElement("div");
    controller.view = document.createElement("div");
    controller.scrollContainer = document.createElement("div");
    controller.dimensions = sheetDimensions();
    controller.onTravelEnd = () => {
      calls.push([
        "public end",
        controller.isOpen,
        controller.isFront,
        controller.staging,
      ]);
    };
    sinon
      .stub(controller.stackingAdapter, "updateTravelProgress")
      .callsFake(() => calls.push("stack progress"));

    controller.open();
    controller.animationTravel.animateToDetent(1, {
      animationConfig: { skip: true },
      onFinish: () => controller.finishOpening(),
    });

    assert.deepEqual(
      calls,
      [["public end", true, true, "none"], "stack progress"],
      "travel settles before notifying consumers and updating the stack"
    );
    controller.cleanup();
  });

  test("cleanup stops an active smooth travel frame loop and callbacks", async function (assert) {
    const animationFrames = stubAnimationFrames();
    const calls = [];
    const controller = new Controller();

    openAtDetent(controller, 1);
    controller.view = document.createElement("div");
    controller.contentWrapper = document.createElement("div");
    controller.scrollContainer = {
      scrollLeft: 0,
      scrollTop: 0,
      scrollTo() {},
    };
    controller.dimensions = sheetDimensions();
    controller.onTravelStart = () => calls.push("start");
    controller.onTravel = () => calls.push("travel");
    controller.onTravelEnd = () => calls.push("end");

    controller.animationTravel.animateToDetent(0, {
      animationConfig: { contentMove: false, duration: 4, easing: "linear" },
    });

    assert.deepEqual(calls, ["start"], "travel starts synchronously");

    animationFrames.flush();
    animationFrames.flush();

    assert.strictEqual(
      animationFrames.size,
      1,
      "the active progress loop has one pending frame"
    );

    controller.cleanup();
    animationFrames.flush(1);
    await Promise.resolve();
    await Promise.resolve();

    assert.deepEqual(
      calls,
      ["start"],
      "cleanup suppresses post-destroy travel and end callbacks"
    );
    assert.strictEqual(
      animationFrames.size,
      0,
      "the cancelled progress loop does not schedule another frame"
    );
  });
});
