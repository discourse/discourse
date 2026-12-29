import { settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import Controller from "discourse/float-kit/components/d-sheet/controller";
import { capabilities } from "discourse/services/capabilities";
import {
  sheetDimensions,
  stubAnimationFrames,
} from "discourse/tests/helpers/d-sheet-animation";
import {
  setupSheetControllerTest,
  stubLayout,
} from "discourse/tests/helpers/d-sheet-controller";
import { fixture } from "discourse/tests/helpers/qunit-helpers";

module("Unit | FloatKit | d-sheet controller", function (hooks) {
  const { createController, openController, openSteppableController } =
    setupSheetControllerTest(hooks);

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
