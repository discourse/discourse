import {
  createTweenFunction,
  generateAnimationConfig,
  supportsLinearEasing,
} from "./animation.js";
import { toKebabCase } from "./css-utils.js";
import {
  createOutletAnimationKeyframe,
  normalizeOutletAnimationConfig,
} from "./outlet-animation-config.js";
import TravelLifecycle from "./travel-lifecycle.js";

const NEVER_CANCELLED = () => false;

export function createTravelEasing(
  progressValues,
  linearEasingSupported = supportsLinearEasing()
) {
  return linearEasingSupported && progressValues.length > 1
    ? `linear(${progressValues.join(",")})`
    : "linear";
}

function setScrollPosition(scrollContainer, scrollAxis, position) {
  if (scrollAxis === "x") {
    scrollContainer.scrollTo(position, 0);
    scrollContainer.scrollLeft = position;
  } else {
    scrollContainer.scrollTo(0, position);
    scrollContainer.scrollTop = position;
  }
}

function revealView(view) {
  const tokens = view?.dataset?.dSheet?.split(/\s+/).filter(Boolean);

  if (!tokens?.includes("hidden")) {
    return;
  }

  view.dataset.dSheet = tokens.filter((token) => token !== "hidden").join(" ");
}

export function resolveTravelTrack(trackToTravelOn, tracks) {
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

function getTravelSegment(progress, detents) {
  if (progress < 0) {
    return [0, 0];
  }
  if (progress > 1) {
    return [1, 1];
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

export function notifySheetsBelow(
  belowSheetsInStack,
  progress,
  isTravelCancelled = NEVER_CANCELLED
) {
  const sumIndex = belowSheetsInStack.length - 1;
  for (const sheet of belowSheetsInStack) {
    const accumulatedProgress =
      (sheet.selfAndAboveTravelProgressSum?.[sumIndex] ?? 0) + progress;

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

function getTransformOrigin(config) {
  const properties =
    config && Object.hasOwn(config, "properties") ? config.properties : config;
  const transformOrigin = properties?.transformOrigin;
  return typeof transformOrigin === "string" ? transformOrigin : undefined;
}

function animateTarget({
  target,
  keyframes,
  animationOptions,
  transformOrigin,
  persistStyle,
  lifecycle,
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
          target.style.setProperty(cssProperty, value);
        }
      });
    }
  });
}

export function resolveDestinationDetent(desiredDetent, activeDetent) {
  return typeof desiredDetent === "number" ? desiredDetent : activeDetent;
}

export function calculateScrollPositionForDetent(config) {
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

export function executeSheetTravel(options) {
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

  const stackingIndex = belowSheetsInStack.length - 1;
  const stackingAnimations = belowSheetsInStack.flatMap((sheet) =>
    sheet.stackingAnimations.map((animation) => ({
      ...animation,
      selfAndAboveTravelProgressSum: sheet.selfAndAboveTravelProgressSum,
    }))
  );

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
  if (progressValuesArray.length % 8 !== 0) {
    filteredProgressValues.push(
      progressValuesArray[progressValuesArray.length - 1]
    );
  }

  const useLinearEasing = supportsLinearEasing();
  const animationOptions = {
    duration,
    delay,
    easing: createTravelEasing(filteredProgressValues, useLinearEasing),
  };
  // With linear() the easing curve supplies all intermediate samples.
  const samples = useLinearEasing
    ? [filteredProgressValues[0], filteredProgressValues.at(-1)]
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
    const allAnimationPromises = [];

    const animateOutlet = (
      { config, target, templates, persistStyle },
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
    for (const animation of stackingAnimations) {
      animateOutlet(
        animation,
        animation.selfAndAboveTravelProgressSum?.[stackingIndex]
      );
    }

    const reportTravelProgress = (progress, segment) => {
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

    return new Promise((resolve) => {
      let startTime = null;
      let stopWatchingCancellation;
      const finish = () => {
        stopWatchingCancellation?.();
        resolve();
      };

      const progressReportLoop = (timestamp) => {
        startTime ??= timestamp;
        const frameIndex = Math.floor(timestamp - startTime);

        if (frameIndex >= progressValuesArray.length) {
          const finalSegment = [destinationDetent, destinationDetent];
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

export function travelToDetent(config) {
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
