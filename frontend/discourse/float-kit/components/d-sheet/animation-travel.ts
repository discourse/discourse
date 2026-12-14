import { prefersReducedMotion } from "discourse/lib/utilities";
import { SPRING_PRESETS } from "./animation.ts";
import type Controller from "./controller.ts";
import { getEdgePadding } from "./dimensions-calculator.ts";
import { travelToDetent } from "./travel.ts";
import type { AnimationOptions, AnimationSettings } from "./types.ts";

type TravelType = "entering" | "exiting" | "stepping";
type Cancelled = () => boolean;

interface TravelOptions {
  animationConfig?: AnimationOptions;
  runOnTravelStart?: boolean;
  onFinish?: () => void;
}

const EXITING_ANIMATION_DEFAULTS = {
  easing: "spring",
  stiffness: 520,
  damping: 44,
  mass: 1,
};
const RECOGNIZED_EASINGS = new Set<string | undefined>([
  "ease",
  "ease-in",
  "ease-out",
  "ease-in-out",
  "linear",
]);

export default class AnimationTravel {
  controller;
  #activeTravelCleanup: (() => void) | null = null;
  #travelToken = 0;

  constructor(controller: Controller) {
    this.controller = controller;
  }

  trackFor(type: TravelType) {
    if (type === "stepping") {
      return;
    }
    const settings = this.#getRawAnimationSettings(type);
    return typeof settings === "object" ? settings?.track : undefined;
  }

  shouldSkip(type: TravelType) {
    return Boolean(this.#getAnimationConfigForTravel(type).skip);
  }

  cancelActiveTravel() {
    this.#travelToken++;
    this.#activeTravelCleanup?.();
    this.#activeTravelCleanup = null;
  }

  animateToDetent(
    detentIndex: number,
    { animationConfig, runOnTravelStart = true, onFinish }: TravelOptions = {}
  ) {
    const c = this.controller;
    const isTravelCancelled = this.#beginTravel();
    const hasProgressValues = c.dimensions?.progressValueAtDetents?.length;

    if (!c.scrollContainer || !c.contentWrapper || !hasProgressValues) {
      onFinish?.();
      return;
    }

    const travelType = this.#determineTravelType(detentIndex);
    const resolvedConfig =
      animationConfig || this.#getAnimationConfigForTravel(travelType);

    let travelCompleted = false;
    const cleanup = travelToDetent({
      ...this.#travelOptions(isTravelCancelled),
      destinationDetent: detentIndex,
      currentDetent: c.activeDetent,
      trackToTravelOn: this.trackFor(travelType),
      animationConfig: resolvedConfig,
      onTravel: c.onTravel,
      onTravelStart: c.onTravelStart,
      runOnTravelStart,
      onTravelEnd: () => {
        travelCompleted = true;
        this.#activeTravelCleanup = null;
        const progress =
          c.dimensions?.exactProgressValueAtDetents?.[c.currentSegment[0]];
        onFinish?.();
        if (isTravelCancelled()) {
          return;
        }
        c.onTravelEnd?.();
        if (!isTravelCancelled() && progress !== undefined) {
          c.lastProcessedProgress = progress;
          c.stackingAdapter?.updateTravelProgress(progress);
        }
      },
    });
    if (!travelCompleted) {
      this.#setActiveTravelCleanup(cleanup, isTravelCancelled);
    }
  }

  recalculateAndTravel(detentIndex: number) {
    const c = this.controller;
    const isTravelCancelled = this.#beginTravel();

    if (!c.scrollContainer || !c.contentWrapper || !c.dimensions) {
      return;
    }

    this.#travelInstantly(detentIndex, detentIndex, isTravelCancelled);
  }

  stepToStuckPosition(direction: "front" | "back") {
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

  #setActiveTravelCleanup(
    cleanup: (() => void) | void,
    isTravelCancelled: Cancelled
  ) {
    if (typeof cleanup !== "function") {
      return;
    }

    if (isTravelCancelled()) {
      cleanup();
    } else {
      this.#activeTravelCleanup = cleanup;
    }
  }

  #resolveAnimationSettings(
    settings: AnimationSettings,
    fallback: AnimationOptions
  ) {
    const isString = typeof settings === "string";
    const options = isString ? null : settings;
    const presetName = isString ? settings : options?.preset;
    const preset = SPRING_PRESETS[presetName as keyof typeof SPRING_PRESETS];

    const hasEasing =
      preset ||
      options?.easing === "spring" ||
      RECOGNIZED_EASINGS.has(options?.easing);

    return {
      skip: prefersReducedMotion(),
      easing: "spring",
      ...options,
      ...(preset ?? {}),
      ...(hasEasing ? {} : fallback),
    };
  }

  #determineTravelType(destinationDetent: number): TravelType {
    if (destinationDetent === 0) {
      return "exiting";
    } else if (this.controller.isOpening) {
      return "entering";
    }
    return "stepping";
  }

  #getRawAnimationSettings(travelType: TravelType) {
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
    }
  }

  #getAnimationConfigForTravel(travelType: TravelType) {
    const fallback =
      travelType === "exiting"
        ? EXITING_ANIMATION_DEFAULTS
        : SPRING_PRESETS.smooth;
    return this.#resolveAnimationSettings(
      this.#getRawAnimationSettings(travelType),
      fallback
    );
  }

  #travelOptions(isTravelCancelled: Cancelled) {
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

  #travelInstantly(
    destinationDetent: number,
    currentDetent: number,
    isTravelCancelled: Cancelled
  ) {
    travelToDetent({
      ...this.#travelOptions(isTravelCancelled),
      destinationDetent,
      currentDetent,
      behavior: "instant",
      runTravelCallbacksAndAnimations: false,
    });
  }
}
