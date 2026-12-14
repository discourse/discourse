import {
  createTweenFunction,
  generateAnimationConfig,
  supportsLinearEasing,
} from "./animation.ts";
import type Controller from "./controller.ts";
import { toKebabCase } from "./css-utils.ts";
import type { Dimensions } from "./dimensions-calculator.ts";
import {
  animationProperties,
  createOutletAnimationKeyframe,
  normalizeOutletAnimationConfig,
} from "./outlet-animation-config.ts";
import type { StackLayer } from "./stacking-adapter.ts";
import TravelLifecycle from "./travel-lifecycle.ts";
import type {
  AnimationOptions,
  AnimationRegistration,
  Edge,
  OutletAnimation,
  Placement,
  Track,
} from "./types.ts";

type Segment = [number, number];
type Axis = "x" | "y";
type Cancelled = () => boolean;

interface ScrollOptions {
  trackToTravelOn: Track;
  destinationDetent: number;
  detentCount: number;
  swipeOutDisabledWithDetent: boolean;
  hasOppositeTracks: boolean;
  contentPlacement: Placement;
  elementsDimensions: Dimensions;
  snapBackAcceleratorSize?: number;
}

interface TravelOptions {
  dimensions: Dimensions | null;
  scrollContainer: HTMLElement | null;
  contentWrapper: HTMLElement | null;
  view: HTMLElement | null;
  tracks: Track;
  travelAnimations: AnimationRegistration[];
  belowSheetsInStack: StackLayer[];
  setSegment(segment: Segment): void;
  swipeOutDisabledWithDetent: boolean;
  contentPlacement: Placement;
  hasOppositeTracks: boolean;
  snapBackAcceleratorTravelAxisSize?: number;
  onProgrammaticScroll?: () => void;
  isTravelCancelled?: Cancelled;
  destinationDetent?: number;
  currentDetent: number;
  trackToTravelOn?: Edge;
  animationConfig?: AnimationOptions;
  onTravel?: Controller["onTravel"];
  onTravelStart?: Controller["onTravelStart"];
  onTravelEnd?: Controller["onTravelEnd"];
  behavior?: "smooth" | "instant";
  runTravelCallbacksAndAnimations?: boolean;
  runOnTravelStart?: boolean;
}

interface SmoothTravel extends TravelOptions {
  destinationDetent: number;
  positionToScrollTo: number;
  scrollAxis: Axis;
  trackToTravelOn: Edge;
  animationConfig: AnimationOptions;
  dimensions: Dimensions;
  scrollContainer: HTMLElement;
  contentWrapper: HTMLElement;
  view: HTMLElement;
}

const NEVER_CANCELLED = () => false;

export function createTravelEasing(
  progressValues: number[],
  linearEasingSupported = supportsLinearEasing()
) {
  return linearEasingSupported && progressValues.length > 1
    ? `linear(${progressValues.join(",")})`
    : "linear";
}

function setScrollPosition(
  scrollContainer: HTMLElement,
  scrollAxis: Axis,
  position: number
) {
  if (scrollAxis === "x") {
    scrollContainer.scrollTo(position, 0);
    scrollContainer.scrollLeft = position;
  } else {
    scrollContainer.scrollTo(0, position);
    scrollContainer.scrollTop = position;
  }
}

function revealView(view: HTMLElement | null) {
  const tokens = view?.dataset?.dSheet?.split(/\s+/).filter(Boolean);

  if (!tokens?.includes("hidden")) {
    return;
  }

  view!.dataset.dSheet = tokens.filter((token) => token !== "hidden").join(" ");
}

export function resolveTravelTrack(
  trackToTravelOn: Edge | undefined,
  tracks: Track
): Edge {
  if (trackToTravelOn) {
    return trackToTravelOn;
  }

  if (tracks === "vertical") {
    return "bottom";
  }

  if (tracks === "horizontal") {
    return "right";
  }

  return tracks;
}

function getTravelSegment(
  progress: number,
  detents: Dimensions["progressValueAtDetents"]
): Segment | null {
  if (progress < 0) {
    return [0, 0];
  }
  if (progress > 1) {
    const lastDetent = detents.length - 1;
    return [lastDetent, lastDetent];
  }

  // Prefer the later detent when tolerance ranges overlap.
  for (let i = detents.length - 1; i >= 0; i--) {
    const { before, after } = detents[i];
    if (
      progress > after &&
      i + 1 < detents.length &&
      progress < detents[i + 1].before
    ) {
      return [i, i + 1];
    }
    if (progress > before && progress < after) {
      return [i, i];
    }
  }

  return null;
}

function runFinalTravelCallbacks({
  progress,
  range,
  progressAtDetents,
  travelAnimations,
  belowSheetsInStack,
  onTravel,
  isTravelCancelled,
}: Pick<
  TravelOptions,
  "travelAnimations" | "belowSheetsInStack" | "onTravel"
> & {
  progress: number;
  range: { start: number; end: number };
  progressAtDetents: number[];
  isTravelCancelled: Cancelled;
}) {
  onTravel?.({ progress, range, progressAtDetents });

  if (isTravelCancelled()) {
    return false;
  }

  const tween = createTweenFunction(progress);

  for (const animation of travelAnimations) {
    animation.callback?.(progress, tween);
    if (isTravelCancelled()) {
      return false;
    }
  }

  return notifySheetsBelow(belowSheetsInStack, progress, isTravelCancelled);
}

function stackingOffsets(layers: StackLayer[]) {
  const offsets = [];
  let progress = 0;
  for (let i = layers.length - 1; i >= 0; i--) {
    offsets[i] = progress;
    progress += layers[i].travelProgress ?? 0;
  }
  return offsets;
}

export function notifySheetsBelow(
  belowSheetsInStack: StackLayer[],
  progress: number,
  isTravelCancelled = NEVER_CANCELLED
) {
  const offsets = stackingOffsets(belowSheetsInStack);
  for (const [index, sheet] of belowSheetsInStack.entries()) {
    const accumulatedProgress = offsets[index] + progress;

    sheet.aggregatedStackingCallback?.(
      accumulatedProgress,
      createTweenFunction(accumulatedProgress)
    );
    if (isTravelCancelled()) {
      return false;
    }
  }

  return true;
}

function getTransformOrigin(config: OutletAnimation) {
  const transformOrigin = animationProperties(config)?.transformOrigin;
  return typeof transformOrigin === "string" ? transformOrigin : undefined;
}

function animateTarget({
  target,
  keyframes,
  animationOptions,
  transformOrigin,
  persistStyle,
  lifecycle,
}: {
  target: HTMLElement;
  keyframes: Record<string, string | number>[];
  animationOptions: KeyframeAnimationOptions;
  transformOrigin?: string;
  persistStyle?: AnimationRegistration["persistStyle"];
  lifecycle: TravelLifecycle;
}) {
  if (transformOrigin) {
    if (persistStyle) {
      persistStyle("transform-origin", transformOrigin);
    } else {
      target.style.transformOrigin = transformOrigin;
    }
  }

  const animation = target.animate(keyframes, animationOptions);
  return lifecycle.waitForAnimation(animation, () => {
    const finalKeyframe = keyframes[keyframes.length - 1];
    if (finalKeyframe) {
      Object.entries(finalKeyframe).forEach(([property, value]) => {
        const cssProperty = toKebabCase(property);
        if (persistStyle) {
          persistStyle(cssProperty, value);
        } else {
          target.style.setProperty(cssProperty, value as string);
        }
      });
    }
  });
}

export function resolveDestinationDetent(
  desiredDetent: number | undefined,
  activeDetent: number
) {
  return typeof desiredDetent === "number" ? desiredDetent : activeDetent;
}

export function calculateScrollPositionForDetent(
  config: ScrollOptions
):
  | { positionToScrollTo: number; scrollAxis: Axis }
  | { positionToScrollTo: null; scrollAxis: null } {
  const {
    trackToTravelOn,
    destinationDetent,
    detentCount,
    swipeOutDisabledWithDetent,
    hasOppositeTracks,
    contentPlacement,
    elementsDimensions,
    snapBackAcceleratorSize,
  } = config;

  if (elementsDimensions.detentMarkers?.length <= destinationDetent - 1) {
    return {
      positionToScrollTo: null,
      scrollAxis: null,
    };
  }

  const isClosedDetent = destinationDetent === 0;
  const isFirstDetent = destinationDetent === 1;
  const isLastDetent = destinationDetent === detentCount;
  const isBackTrack =
    trackToTravelOn === "right" || trackToTravelOn === "bottom";

  const viewSize = elementsDimensions.view.travelAxis.unitless;
  const contentSize = elementsDimensions.content.travelAxis.unitless;
  const acceleratorSize =
    elementsDimensions.snapOutAccelerator.travelAxis.unitless;
  const detentMarkers = elementsDimensions.detentMarkers;
  const detentOffset = isClosedDetent
    ? 0
    : detentMarkers[destinationDetent - 1].accumulatedOffsets.travelAxis
        .unitless;

  let scrollPosition = 0;

  if (hasOppositeTracks) {
    if (isLastDetent) {
      scrollPosition =
        viewSize - (viewSize - contentSize) / 2 + acceleratorSize;
    } else if (isClosedDetent) {
      scrollPosition = isBackTrack ? 0 : 10000;
    }
  } else if (isBackTrack) {
    if (isLastDetent) {
      scrollPosition = 10000;
    } else if (
      (swipeOutDisabledWithDetent && isFirstDetent) ||
      isClosedDetent
    ) {
      scrollPosition = 0;
    } else {
      scrollPosition = swipeOutDisabledWithDetent
        ? detentOffset - detentMarkers[0].travelAxis.unitless
        : detentOffset + acceleratorSize;
    }
  } else if (trackToTravelOn === "left" || trackToTravelOn === "top") {
    const effectiveAcceleratorSize = snapBackAcceleratorSize ?? acceleratorSize;
    const acceleratorAdjustment =
      swipeOutDisabledWithDetent && isFirstDetent
        ? 2 * effectiveAcceleratorSize
        : isLastDetent
          ? 0
          : effectiveAcceleratorSize;

    if (contentPlacement === "center") {
      scrollPosition = isClosedDetent
        ? contentSize +
          (viewSize - contentSize) / 2 -
          detentOffset +
          acceleratorAdjustment
        : 0;
    } else {
      scrollPosition = contentSize - detentOffset + acceleratorAdjustment;
    }
  }

  return {
    positionToScrollTo: scrollPosition,
    scrollAxis:
      trackToTravelOn === "left" ||
      trackToTravelOn === "right" ||
      trackToTravelOn === "horizontal"
        ? "x"
        : "y",
  };
}

/** Animate from the current visual offset to a precomputed scroll position. */
export function executeSheetTravel(options: SmoothTravel) {
  const {
    destinationDetent,
    setSegment,
    view,
    scrollContainer,
    contentWrapper,
    travelAnimations,
    belowSheetsInStack,
    contentPlacement,
    positionToScrollTo,
    scrollAxis,
    animationConfig,
    onTravel,
    onTravelStart,
    onTravelEnd,
    runOnTravelStart,
    dimensions,
    trackToTravelOn,
    isTravelCancelled = NEVER_CANCELLED,
  } = options;

  const lifecycle = new TravelLifecycle(isTravelCancelled);

  if (runOnTravelStart && onTravelStart) {
    onTravelStart();
  }

  if (lifecycle.cancelled) {
    return () => lifecycle.cancel();
  }

  const shouldAnimateContent =
    !Object.hasOwn(animationConfig, "contentMove") ||
    animationConfig.contentMove;

  const viewTravelSize = dimensions.view.travelAxis.unitless;
  const contentTravelSize = dimensions.content.travelAxis.unitless;
  const effectiveContentSize =
    contentPlacement !== "center"
      ? contentTravelSize
      : contentTravelSize + (viewTravelSize - contentTravelSize) / 2;

  const viewRect = view.getBoundingClientRect();
  const contentWrapperRect = contentWrapper.getBoundingClientRect();
  const verticalOffset = contentWrapperRect.top - viewRect.top;
  const horizontalOffset = contentWrapperRect.left - viewRect.left;

  let currentOffset = 0;
  switch (trackToTravelOn) {
    case "top":
      currentOffset = verticalOffset + effectiveContentSize;
      break;
    case "bottom":
      currentOffset = verticalOffset - effectiveContentSize;
      break;
    case "left":
      currentOffset = horizontalOffset + effectiveContentSize;
      break;
    case "right":
      currentOffset = horizontalOffset - effectiveContentSize;
      break;
  }

  const currentProgress = Math.max(
    Math.abs(currentOffset) / effectiveContentSize,
    0
  );

  const detents = dimensions.progressValueAtDetents;
  const targetProgress = detents[destinationDetent].exact;
  const progressDelta = targetProgress - currentProgress;

  const targetPosition = targetProgress * effectiveContentSize;
  const targetOffset =
    trackToTravelOn === "left" || trackToTravelOn === "top"
      ? targetPosition
      : -targetPosition;

  const { progressValuesArray, duration, delay } = generateAnimationConfig({
    origin: currentOffset,
    destination: targetOffset,
    animationConfig,
  });

  if (progressValuesArray.length === 0) {
    revealView(view);
    setScrollPosition(scrollContainer, scrollAxis, positionToScrollTo);
    setSegment([destinationDetent, destinationDetent]);
    onTravelEnd?.();
    return () => lifecycle.cancel();
  }

  const filteredProgressValues = [];
  for (let i = 0; i < progressValuesArray.length - 1; i += 8) {
    filteredProgressValues.push(progressValuesArray[i]);
  }
  const lastSample = progressValuesArray[progressValuesArray.length - 1];
  filteredProgressValues.push(lastSample);

  const useLinearEasing = supportsLinearEasing();
  const animationOptions: KeyframeAnimationOptions = {
    duration,
    delay,
    fill: "backwards",
    easing: createTravelEasing(filteredProgressValues, useLinearEasing),
  };
  // With linear() the easing curve supplies all intermediate samples.
  const samples = useLinearEasing
    ? [filteredProgressValues[0], lastSample]
    : filteredProgressValues;

  const animateContent = () => {
    const distance = currentOffset - targetOffset;
    if (!shouldAnimateContent || distance === 0) {
      return;
    }

    const axis = scrollAxis === "x" ? "X" : "Y";
    const keyframes = samples.map((value) => ({
      transform: `translate${axis}(${distance * (1 - value)}px)`,
    }));
    return lifecycle.waitForAnimation(
      contentWrapper.animate(keyframes, animationOptions)
    );
  };

  const animateTravelCallbacks = () => {
    const progressValues = samples.map(
      (value) => currentProgress + progressDelta * value
    );
    const allAnimationPromises: Promise<void>[] = [];

    const animateOutlet = (
      { config, target, templates, persistStyle }: AnimationRegistration,
      offset = 0
    ) => {
      if (!config || !target) {
        return;
      }

      templates ??= normalizeOutletAnimationConfig(config).templates;
      const keyframes = progressValues.map((progress) =>
        createOutletAnimationKeyframe(templates, offset + progress)
      );
      allAnimationPromises.push(
        animateTarget({
          target,
          keyframes,
          animationOptions,
          transformOrigin: getTransformOrigin(config),
          persistStyle,
          lifecycle,
        })
      );
    };

    for (const animation of travelAnimations) {
      animateOutlet(animation);
    }
    const offsets = stackingOffsets(belowSheetsInStack);
    for (const [index, sheet] of belowSheetsInStack.entries()) {
      for (const animation of sheet.stackingAnimations) {
        animateOutlet(animation, offsets[index]);
      }
    }

    const reportTravelProgress = (progress: number, segment: Segment) => {
      for (const travelAnimation of travelAnimations) {
        if (travelAnimation.callback && !travelAnimation.config) {
          travelAnimation.callback(progress);
          if (lifecycle.cancelled) {
            return false;
          }
        }
      }

      onTravel?.({
        progress,
        range: { start: segment[0], end: segment[1] },
        progressAtDetents: dimensions.exactProgressValueAtDetents,
      });

      if (lifecycle.cancelled) {
        return false;
      }

      setSegment(segment);
      return !lifecycle.cancelled;
    };

    return new Promise<void>((resolve) => {
      let startTime: number | null = null;
      let stopWatchingCancellation: (() => void) | undefined = undefined;
      const finish = () => {
        stopWatchingCancellation?.();
        resolve();
      };

      const progressReportLoop = (timestamp: number) => {
        startTime ??= timestamp + delay;
        const frameIndex = Math.floor(timestamp - startTime);

        if (frameIndex < 0) {
          lifecycle.requestFrame(progressReportLoop);
          return;
        }

        if (frameIndex >= progressValuesArray.length) {
          const finalSegment: Segment = [destinationDetent, destinationDetent];
          if (reportTravelProgress(targetProgress, finalSegment)) {
            Promise.all(allAnimationPromises).then(finish);
          } else {
            finish();
          }
          return;
        }

        const progress =
          currentProgress + progressDelta * progressValuesArray[frameIndex];
        const segment = getTravelSegment(progress, detents);
        if (segment && !reportTravelProgress(progress, segment)) {
          finish();
          return;
        }

        lifecycle.requestFrame(progressReportLoop);
      };

      stopWatchingCancellation = lifecycle.onCancel(finish);
      lifecycle.requestFrame(progressReportLoop);
    });
  };

  lifecycle.requestFrame(() => {
    lifecycle.requestFrame(() => {
      revealView(view);
      scrollContainer.scrollTo({
        left: scrollAxis === "x" ? positionToScrollTo : 0,
        top: scrollAxis === "y" ? positionToScrollTo : 0,
      });

      Promise.all([animateContent(), animateTravelCallbacks()]).then(() => {
        if (!lifecycle.cancelled) {
          onTravelEnd?.();
        }
      });
    });
  });

  return () => lifecycle.cancel();
}

/** Move to a detent and return a cancellation callback for animated travel. */
export function travelToDetent(config: TravelOptions) {
  const {
    destinationDetent,
    currentDetent,
    dimensions,
    scrollContainer,
    view,
    tracks,
    travelAnimations,
    belowSheetsInStack,
    trackToTravelOn,
    runTravelCallbacksAndAnimations = true,
    runOnTravelStart = true,
    animationConfig,
    onTravel,
    onTravelStart,
    onTravelEnd,
    onProgrammaticScroll,
    snapBackAcceleratorTravelAxisSize,
    swipeOutDisabledWithDetent,
    setSegment,
    contentPlacement,
    hasOppositeTracks,
    isTravelCancelled = NEVER_CANCELLED,
  } = config;

  if (destinationDetent === undefined && currentDetent === null) {
    return;
  }

  if (!scrollContainer || !dimensions?.content) {
    return;
  }

  const resolvedDestination = resolveDestinationDetent(
    destinationDetent,
    currentDetent
  );

  const trackToTravelOnResolved = resolveTravelTrack(trackToTravelOn, tracks);

  const scrollInfo = calculateScrollPositionForDetent({
    destinationDetent: resolvedDestination,
    detentCount: dimensions.detentMarkers.length,
    trackToTravelOn: trackToTravelOnResolved,
    swipeOutDisabledWithDetent,
    hasOppositeTracks,
    contentPlacement,
    snapBackAcceleratorSize: snapBackAcceleratorTravelAxisSize,
    elementsDimensions: dimensions,
  });

  const { positionToScrollTo, scrollAxis } = scrollInfo;

  if (positionToScrollTo === null || scrollAxis === null) {
    return;
  }

  const behavior =
    config.behavior || (animationConfig?.skip ? "instant" : "smooth");

  if (isTravelCancelled()) {
    return;
  }

  onProgrammaticScroll?.();

  if (behavior === "smooth") {
    return executeSheetTravel({
      ...config,
      destinationDetent: resolvedDestination,
      positionToScrollTo,
      scrollAxis,
      runOnTravelStart,
      trackToTravelOn: trackToTravelOnResolved,
    } as SmoothTravel);
  }

  if (runTravelCallbacksAndAnimations && runOnTravelStart) {
    onTravelStart?.();
  }

  if (isTravelCancelled()) {
    return;
  }

  revealView(view);
  setScrollPosition(scrollContainer, scrollAxis, positionToScrollTo);
  setSegment([resolvedDestination, resolvedDestination]);

  if (!runTravelCallbacksAndAnimations) {
    return;
  }

  const travelCompleted = runFinalTravelCallbacks({
    progress: dimensions.progressValueAtDetents[resolvedDestination].exact,
    range: { start: resolvedDestination, end: resolvedDestination },
    progressAtDetents: dimensions.exactProgressValueAtDetents,
    travelAnimations,
    belowSheetsInStack,
    onTravel,
    isTravelCancelled,
  });
  if (travelCompleted) {
    onTravelEnd?.();
  }
}
