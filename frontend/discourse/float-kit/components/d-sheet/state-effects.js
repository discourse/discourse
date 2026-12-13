import { EVENTS } from "./state-machine-events.js";

export function buildStateEffects(controller) {
  return [
    {
      machine: "staging",
      state: "opening",
      callback: () => controller.ensurePresented(),
    },
    {
      machine: "staging",
      state: "opening",
      timing: "before-paint",
      callback: () => controller.handleOpeningTravelStart(),
    },
    {
      machine: "staging",
      state: "opening",
      timing: "after-paint",
      callback: () => {
        controller.timeoutManager.scheduleAnimationFrame(
          "stagingOpeningReady",
          () => controller.state.openness.readyToOpen(false)
        );
      },
    },
    {
      machine: "staging",
      state: "open",
      callback: () => controller.handleSkippedOpening(),
    },
    {
      machine: "staging",
      state: "open",
      callback: () => controller.ensurePresented(),
    },
    {
      machine: "staging",
      state: "open",
      timing: "after-paint",
      callback: () => {
        controller.timeoutManager.scheduleAnimationFrame(
          "stagingOpenReady",
          () => controller.completeSkippedOpening()
        );
      },
    },
    {
      machine: "staging",
      state: "closing",
      callback: () => controller.ensureDismissed(),
    },
    {
      machine: "staging",
      state: "closing",
      timing: "after-paint",
      callback: () => {
        controller.handleStateTransition({ type: EVENTS.READY_TO_CLOSE });
      },
    },
    {
      machine: "openness",
      state: "opening",
      timing: "before-paint",
      callback: () => controller.handleOpening(),
    },
    {
      machine: "elementsReady",
      state: "true",
      guard: () => controller.state.openness.current === "opening",
      callback: () => controller.startOpeningAnimation(),
    },
    {
      machine: "openness",
      state: "open",
      callback: () => controller.handleOpen(),
    },
    {
      machine: "openness",
      state: "open",
      timing: "after-paint",
      guard: () => controller.state.staging.isNone,
      callback: () => controller.setupIntersectionObserver(),
    },
    {
      machine: "openness",
      state: "open",
      timing: "before-paint",
      guard: () => controller.state.skip.isOpening,
      callback: () => controller.startSkippedOpeningTravel(),
    },
    {
      machine: "openness",
      state: "open",
      type: "exit",
      callback: () => {
        controller.cleanupIntersectionObserver();
        controller.timeoutManager.clear("scrollEnd");
        controller.resetWebkitSmallSpacerTransform();
      },
    },
    {
      machine: "openness",
      state: "open",
      type: "exit",
      callback: () => controller.handleManualTravelEnd(),
    },
    {
      machine: "openness",
      state: "open.swipe:ongoing",
      callback: () => controller.handleManualTravelStart(),
    },
    {
      machine: "openness",
      state: "open.swipe:ended",
      callback: () => controller.handleManualTravelEnd(),
    },
    {
      machine: "openness",
      state: [
        "open.evaluateCloseMessage:true",
        "open.evaluateCloseMessage:false",
      ],
      transition: EVENTS.CLOSE,
      type: "transition",
      callback: () => controller.evaluateCloseMessage(),
    },
    {
      machine: "openness",
      state: [
        "open.evaluateStepMessage:true",
        "open.evaluateStepMessage:false",
      ],
      transition: EVENTS.STEP,
      type: "transition",
      callback: (message) => controller.evaluateStepMessage(message),
    },
    {
      machine: "openness",
      state: "closing",
      callback: () => controller.handleClosing(),
    },
    {
      machine: "openness",
      state: "closed.status:pending",
      callback: () => controller.handleClosedPending(),
    },
    {
      machine: "openness",
      state: "closed.status:pending",
      callback: () => controller.state.openness.swipeReset(),
    },
    {
      machine: "openness",
      state: "closed.status:safe-to-unmount",
      callback: () => controller.handleClosedSafeToUnmount(),
    },
    {
      machine: "longRunning",
      state: "false",
      timing: "before-paint",
      callback: () => controller.removeAllOutletPersistedStyles(),
    },
    {
      machine: "openness",
      state: "closed.status:preparing-opening",
      timing: "after-paint",
      callback: () => controller.state.beginEnterAnimation(false),
    },
    {
      machine: "openness",
      state: "closed.status:preparing-open",
      timing: "after-paint",
      callback: () => controller.state.beginEnterAnimation(true),
    },
    {
      machine: "position",
      state: ["front.status:idle", "covered.status:idle"],
      type: "transition",
      transition: EVENTS.READY_TO_GO_DOWN,
      callback: () => {
        controller.coveredCount++;
        controller.stackingAdapter.updateStackingIndexWithPositionValue();
      },
    },
    {
      machine: "position",
      state: "covered.status:going-down",
      callback: () => controller.state.staging.goDown(),
    },
    {
      machine: "position",
      state: "covered.status:idle",
      callback: () => {
        if (
          controller.state.staging.matches("going-down") ||
          controller.state.staging.matches("go-down")
        ) {
          controller.state.staging.advance();
        }
      },
    },
    {
      machine: "position",
      state: "covered.status:going-up",
      callback: () => controller.state.staging.goUp(),
    },
    {
      machine: "position",
      state: "covered.status:indeterminate",
      callback: () => {
        controller.coveredCount--;
        controller.stackingAdapter?.updateStackingIndexWithPositionValue();

        if (controller.state.staging.matches("going-up")) {
          controller.state.staging.advance();
        }

        if (controller.coveredCount === 0) {
          controller.state.position.goToFrontIdle();
        } else {
          controller.state.position.goToCoveredIdle();
        }
      },
    },
    {
      machine: "position",
      state: "covered.status:come-back",
      callback: () => controller.state.position.advanceTransient(),
    },
    {
      machine: "openness",
      state: "open.scroll:ongoing",
      callback: () => {
        controller.markScrollOccurred();
        const currentProgress =
          controller.lastProcessedProgress ??
          controller.dimensions?.progressValueAtDetents?.[
            controller.currentSegment[1]
          ]?.exact ??
          0;
        controller.progressSmoother =
          controller.createProgressSmoother(currentProgress);
      },
    },
    {
      machine: "openness",
      state: "open.scroll:ended",
      timing: "after-paint",
      callback: () => controller.handleScrollEndedAfterPaint(),
    },
    ...[
      "none",
      "opening",
      "open",
      "stepping",
      "closing",
      "go-down",
      "going-down",
      "going-up",
    ].map((state) => ({
      machine: "staging",
      state,
      callback: () => controller.stackingAdapter?.updateStagingInStack(state),
    })),
    {
      machine: "staging",
      state: "stepping",
      timing: "after-paint",
      callback: (message) => controller.handleStepMessage(message),
    },
    {
      machine: "touch",
      state: "ended",
      callback: () => controller.handleTouchEnded(),
    },
  ];
}
