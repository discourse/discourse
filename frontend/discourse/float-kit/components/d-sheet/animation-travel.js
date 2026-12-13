import { prefersReducedMotion } from "discourse/lib/utilities";
import { SPRING_PRESETS } from "./animation.js";
import { getEdgePadding } from "./dimensions-calculator.js";
import { travelToDetent } from "./travel.js";

const EXITING_ANIMATION_DEFAULTS = {
  easing: "spring",
  stiffness: 520,
  damping: 44,
  mass: 1,
};
const RECOGNIZED_EASINGS = new Set([
  "ease",
  "ease-in",
  "ease-out",
  "ease-in-out",
  "linear",
]);

export default class AnimationTravel {
  controller;
  #activeTravelCleanup = null;
  #travelToken = 0;

  constructor(controller) {
    this.controller = controller;
  }

  syncSkipStates() {
    const openingShouldSkip = Boolean(
      this.#getAnimationConfigForTravel("entering").skip
    );
    const closingShouldSkip = Boolean(
      this.#getAnimationConfigForTravel("exiting").skip
    );
    const { skip } = this.controller.state;

    if (skip.isOpening !== openingShouldSkip) {
      if (openingShouldSkip) {
        skip.enableOpening();
      } else {
        skip.disableOpening();
      }
    }

    if (skip.isClosing !== closingShouldSkip) {
      if (closingShouldSkip) {
        skip.enableClosing();
      } else {
        skip.disableClosing();
      }
    }
  }

  cancelActiveTravel() {
    this.#travelToken++;
    this.#activeTravelCleanup?.();
    this.#activeTravelCleanup = null;
  }

  animateToDetent(
    detentIndex,
    animationConfig = null,
    behavior = null,
    runOnTravelStart = true
  ) {
    const c = this.controller;
    const isTravelCancelled = this.#beginTravel();
    const hasProgressValues = c.dimensions?.progressValueAtDetents?.length;

    if (!c.scrollContainer || !c.contentWrapper || !hasProgressValues) {
      const advanceStaging =
        c.state.openness.isOpening ||
        (c.state.openness.isClosing && detentIndex === 0);

      if (advanceStaging) {
        c.state.openness.completeAnimation();
        c.state.staging.advance();
      }
      if (c.state.position.isFrontOpening || c.state.position.isFrontClosing) {
        c.state.position.advance();
        c.stackingAdapter?.notifyParentPositionMachineNext();
      }
      if (advanceStaging) {
        c.scheduleTrackDimensionRecalculation();
      }
      return;
    }

    const travelType = this.#determineTravelType(detentIndex);
    const resolvedConfig =
      animationConfig || this.#getAnimationConfigForTravel(travelType);

    const settings = this.#getRawAnimationSettings(travelType);
    const trackToTravelOn =
      travelType !== "stepping" && typeof settings === "object"
        ? settings?.track
        : undefined;

    let travelCompleted = false;
    const cleanup = travelToDetent({
      ...this.#travelOptions(isTravelCancelled),
      destinationDetent: detentIndex,
      currentDetent: c.activeDetent,
      trackToTravelOn,
      behavior,
      animationConfig: resolvedConfig,
      onTravel: c.onTravel,
      onTravelStart: c.onTravelStart,
      runOnTravelStart,
      onTravelEnd: () => {
        travelCompleted = true;
        this.#handleTravelEnd();
      },
    });
    if (!travelCompleted) {
      this.#setActiveTravelCleanup(cleanup, isTravelCancelled);
    }
  }

  recalculateAndTravel(detentIndex) {
    const c = this.controller;
    const isTravelCancelled = this.#beginTravel();

    if (!c.scrollContainer || !c.contentWrapper || !c.dimensions) {
      return;
    }

    this.#travelInstantly(detentIndex, detentIndex, isTravelCancelled);
  }

  stepToStuckPosition(direction) {
    const c = this.controller;
    const isTravelCancelled = this.#beginTravel();

    if (!c.scrollContainer || !c.dimensions?.detentMarkers) {
      return;
    }

    const lastDetent = c.dimensions.detentMarkers.length;
    const destinationDetent = direction === "front" ? lastDetent : 1;

    this.#travelInstantly(destinationDetent, c.activeDetent, isTravelCancelled);
  }

  #beginTravel() {
    this.cancelActiveTravel();
    const token = this.#travelToken;
    const controller = this.controller;

    return () =>
      token !== this.#travelToken ||
      controller.isDestroying ||
      controller.isDestroyed;
  }

  #setActiveTravelCleanup(cleanup, isTravelCancelled) {
    if (typeof cleanup !== "function") {
      return;
    }

    if (isTravelCancelled()) {
      cleanup();
    } else {
      this.#activeTravelCleanup = cleanup;
    }
  }

  #resolveAnimationSettings(settings, fallback) {
    const isString = typeof settings === "string";
    const presetName = isString ? settings : settings?.preset;
    const preset = SPRING_PRESETS[presetName];

    const hasEasing =
      preset ||
      settings?.easing === "spring" ||
      RECOGNIZED_EASINGS.has(settings?.easing);

    return {
      skip: prefersReducedMotion(),
      easing: "spring",
      ...(isString ? {} : settings),
      ...(preset ?? {}),
      ...(hasEasing ? {} : fallback),
    };
  }

  #determineTravelType(destinationDetent) {
    if (destinationDetent === 0) {
      return "exiting";
    } else if (this.controller.activeDetent === 0) {
      return "entering";
    }
    return "stepping";
  }

  #getRawAnimationSettings(travelType) {
    const {
      enteringAnimationSettings,
      exitingAnimationSettings,
      steppingAnimationSettings,
    } = this.controller;

    switch (travelType) {
      case "entering":
        return enteringAnimationSettings;
      case "exiting":
        return exitingAnimationSettings;
      case "stepping":
        return steppingAnimationSettings ?? enteringAnimationSettings;
      default:
        return null;
    }
  }

  #getAnimationConfigForTravel(travelType) {
    const fallback =
      travelType === "exiting"
        ? EXITING_ANIMATION_DEFAULTS
        : SPRING_PRESETS.smooth;
    return this.#resolveAnimationSettings(
      this.#getRawAnimationSettings(travelType),
      fallback
    );
  }

  #travelOptions(isTravelCancelled) {
    const sheet = this.controller;
    return {
      dimensions: sheet.dimensions,
      scrollContainer: sheet.scrollContainer,
      contentWrapper: sheet.contentWrapper,
      view: sheet.view,
      tracks: sheet.tracks,
      travelAnimations: sheet.travelAnimations,
      belowSheetsInStack: sheet.belowSheetsInStack,
      setSegment: sheet.setSegment,
      swipeOutDisabledWithDetent: sheet.swipeOutDisabledWithDetent,
      contentPlacement: sheet.contentPlacement,
      hasOppositeTracks: sheet.isCenteredTrack,
      snapBackAcceleratorTravelAxisSize: getEdgePadding(sheet),
      onProgrammaticScroll: sheet.markProgrammaticScroll,
      isTravelCancelled,
    };
  }

  #handleTravelEnd() {
    this.#activeTravelCleanup = null;
    const c = this.controller;
    if (c.isDestroying || c.isDestroyed) {
      return;
    }

    const exactProgress =
      c.dimensions?.exactProgressValueAtDetents?.[c.currentSegment[0]];
    const animationState = c.state.staging.current;
    const wasOpening = c.state.openness.isOpening;
    const wasClosing = c.state.openness.isClosing;
    const wasOpen = c.state.openness.isOpen;
    const shouldAdvancePosition =
      c.state.position.isFrontOpening || c.state.position.isFrontClosing;
    const shouldAdvanceAnimation = ["opening", "stepping", "closing"].includes(
      animationState
    );
    const wasStepping = animationState === "stepping";

    if (wasOpening || wasClosing) {
      c.state.openness.completeAnimation();
    }

    if (shouldAdvancePosition) {
      c.state.position.advance();
      c.stackingAdapter?.notifyParentPositionMachineNext();
    }

    if (shouldAdvanceAnimation) {
      c.state.staging.advance();
      c.scheduleTrackDimensionRecalculation();
    }

    if (wasOpen && wasStepping) {
      c.updateTravelStatus("idleInside");
    }

    c.onTravelEnd?.();

    if (exactProgress !== undefined) {
      c.lastProcessedProgress = exactProgress;
      c.stackingAdapter?.updateTravelProgress(exactProgress);
    }
  }

  #travelInstantly(destinationDetent, currentDetent, isTravelCancelled) {
    travelToDetent({
      ...this.#travelOptions(isTravelCancelled),
      destinationDetent,
      currentDetent,
      behavior: "instant",
      runTravelCallbacksAndAnimations: false,
    });
  }
}
