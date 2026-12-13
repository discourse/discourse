import {
  createTweenFunction,
  generateAnimationConfig,
  supportsLinearEasing,
} from "./animation.ts";
import type Controller from "./controller.ts";
import { toKebabCase } from "./css-utils.ts";
import {
  centeredTravelSize,
  type Dimensions,
} from "./dimensions-calculator.ts";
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
  travelAnimations: ReadonlySet<AnimationRegistration>;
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
  if (!view?.dataset?.dSheet) {
    return;
  }
  const tokens = view.dataset.dSheet.split(/\s+/).filter(Boolean);
  if (!tokens.includes("hidden")) {
    return;
  }

  view.dataset.dSheet = tokens.filter((token) => token !== "hidden").join(" ");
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
  const applyStyle =
    persistStyle ??
    ((property: string, value: string | number) => {
      target.style.setProperty(property, String(value));
    });
  if (transformOrigin) {
    applyStyle("transform-origin", transformOrigin);
  }

  const animation = target.animate(keyframes, animationOptions);
  return lifecycle.waitForAnimation(animation, () => {
    const finalKeyframe = keyframes.at(-1);
    if (!finalKeyframe) {
      return;
    }
    for (const [property, value] of Object.entries(finalKeyframe)) {
      applyStyle(toKebabCase(property), value);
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
        centeredTravelSize(viewSize, contentSize) + acceleratorSize;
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
        ? centeredTravelSize(viewSize, contentSize) -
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

function measureTravel({
  contentPlacement,
  contentWrapper,
  destinationDetent,
  dimensions,
  scrollAxis,
  trackToTravelOn,
  view,
}: SmoothTravel) {
  const viewSize = dimensions.view.travelAxis.unitless;
  const contentSize = dimensions.content.travelAxis.unitless;
  const size =
    contentPlacement === "center"
      ? centeredTravelSize(viewSize, contentSize)
      : contentSize;

  const edge = scrollAxis === "x" ? "left" : "top";
  const direction = trackToTravelOn === edge ? 1 : -1;
  const viewStart = view.getBoundingClientRect()[edge];
  const contentStart = contentWrapper.getBoundingClientRect()[edge];
  const currentOffset = contentStart - viewStart + direction * size;
  const targetProgress =
    dimensions.progressValueAtDetents[destinationDetent].exact;

  return {
    currentOffset,
    currentProgress: Math.abs(currentOffset) / size,
    targetOffset: direction * targetProgress * size,
    targetProgress,
  };
}

function animateOutlets(
  { travelAnimations, belowSheetsInStack }: SmoothTravel,
  progressValues: number[],
  animationOptions: KeyframeAnimationOptions,
  lifecycle: TravelLifecycle
) {
  const animations: Promise<void>[] = [];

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
    animations.push(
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

  return animations;
}

function reportTravelProgress(
  { travelAnimations, onTravel, dimensions, setSegment }: SmoothTravel,
  lifecycle: TravelLifecycle,
  progress: number,
  segment: Segment
) {
  for (const animation of travelAnimations) {
    if (animation.config) {
      continue;
    }
    animation.callback(progress);
    if (lifecycle.cancelled) {
      return false;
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
}

/** Animate from the current visual offset to a precomputed scroll position. */
export function executeSheetTravel(options: SmoothTravel) {
  const {
    destinationDetent,
    setSegment,
    view,
    scrollContainer,
    contentWrapper,
    positionToScrollTo,
    scrollAxis,
    animationConfig,
    onTravelStart,
    onTravelEnd,
    runOnTravelStart,
    dimensions,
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

  const { currentOffset, currentProgress, targetOffset, targetProgress } =
    measureTravel(options);
  const progressDelta = targetProgress - currentProgress;
  const detents = dimensions.progressValueAtDetents;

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
    const animations = animateOutlets(
      options,
      progressValues,
      animationOptions,
      lifecycle
    );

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
          if (
            reportTravelProgress(
              options,
              lifecycle,
              targetProgress,
              finalSegment
            )
          ) {
            Promise.all(animations).then(finish);
          } else {
            finish();
          }
          return;
        }

        const progress =
          currentProgress + progressDelta * progressValuesArray[frameIndex];
        const segment = getTravelSegment(progress, detents);
        if (
          segment &&
          !reportTravelProgress(options, lifecycle, progress, segment)
        ) {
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

  if (
    behavior === "smooth" &&
    view &&
    config.contentWrapper &&
    dimensions.content.travelAxis.unitless > 0
  ) {
    return executeSheetTravel({
      ...config,
      animationConfig: animationConfig ?? {},
      contentWrapper: config.contentWrapper,
      destinationDetent: resolvedDestination,
      dimensions,
      positionToScrollTo,
      scrollAxis,
      scrollContainer,
      runOnTravelStart,
      trackToTravelOn: trackToTravelOnResolved,
      view,
    });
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
