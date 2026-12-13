import { tracked } from "@glimmer/tracking";
import { cancel, schedule } from "@ember/runloop";
import { capabilities } from "discourse/services/capabilities";
import { createTweenFunction } from "./animation.js";
import type Controller from "./controller.js";

type Edge = "back" | "front";

const WEBKIT_SMALL_SPACER_TRANSFORMS: Record<string, string> = {
  bottom: "translateY(-2px)",
  horizontal: "translateX(-2px)",
  left: "translateX(2px)",
  right: "translateX(-2px)",
  top: "translateY(2px)",
  vertical: "translateY(-2px)",
};

/** Owns native input for one presentation, including its deferred snap corrections. */
export default class SheetGestures {
  /** Drives the scroll sampling modifier until the sheet settles on a detent. */
  @tracked isScrolling = false;
  @tracked stuck: Edge | null = null;

  isMoving = false;
  isSwiping = false;
  isTouching = false;
  isReadyToStep = false;

  #controller: Controller;
  #disposed = false;
  #pendingRender: ReturnType<typeof schedule> | null = null;
  #programmaticScrollPending = false;
  #scrollOccurred = false;
  #smoothProgress?: (progress: number) => number;
  #webkitSpacerApplied = false;

  constructor(controller: Controller) {
    this.#controller = controller;
  }

  get #canSample(): boolean {
    const sheet = this.#controller;
    return (
      !this.#disposed &&
      sheet.isOpen &&
      Boolean(sheet.scrollContainer && sheet.dimensions)
    );
  }

  get #shouldCorrectEdge(): boolean {
    return (
      !this.#controller.isStepping &&
      this.#controller.edgeAlignedNoOvershoot &&
      this.#controller.snapToEndDetentsAcceleration === "auto"
    );
  }

  /** A detent step needs the layout produced by the last scroll or opening. */
  afterPaint(): void {
    if (this.#disposed || this.isScrolling) {
      return;
    }

    this.#cancelPaint();
    this.#pendingRender = schedule("afterRender", () => {
      this.#pendingRender = null;
      if (this.#disposed || this.isScrolling) {
        return;
      }

      this.#controller.timeoutManager.scheduleAnimationFrame(
        "scrollPaint",
        () => {
          if (!this.#disposed && this.#controller.isOpen && !this.isScrolling) {
            this.isReadyToStep = true;
            this.#controller.session?.flushPendingStep();
          }
        }
      );
    });
  }

  /** Ignore the next native event as a gesture, but still refresh its quiet period. */
  markProgrammaticScroll(): void {
    this.#programmaticScrollPending = true;
  }

  handleScrollStateChange(): void {
    const programmatic = this.#programmaticScrollPending;
    this.#programmaticScrollPending = false;

    if (!this.#canSample) {
      return;
    }

    this.#controller.timeoutManager.schedule(
      "scrollEnd",
      () => this.#settle(),
      200
    );
    if (!programmatic) {
      this.startScroll();
      if (!this.stuck) {
        this.isMoving = true;
        this.startSwipe();
      }
    }
  }

  startScroll(): void {
    if (this.#disposed || this.isScrolling) {
      return;
    }

    this.#cancelPaint();
    this.isReadyToStep = false;
    this.isScrolling = true;
    this.#scrollOccurred = true;
    const { currentSegment, dimensions, lastProcessedProgress } =
      this.#controller;
    this.#smoothProgress = this.createProgressSmoother(
      lastProcessedProgress ??
        dimensions?.progressValueAtDetents?.[currentSegment[1]]?.exact ??
        0
    );
  }

  endScroll(): void {
    if (!this.isScrolling) {
      return;
    }

    this.isScrolling = false;
    this.#smoothProgress = undefined;
    this.afterPaint();
  }

  startSwipe(): void {
    if (this.#disposed || this.isSwiping) {
      return;
    }

    this.isSwiping = true;
    this.#controller.onTravelStart?.();
    if (this.isSwiping) {
      this.#controller.updateTravelStatus("stepping");
    }
  }

  endSwipe(): void {
    if (!this.isSwiping) {
      return;
    }

    this.isSwiping = false;
    const controller = this.#controller;
    if (controller.isDestroying) {
      return;
    }

    const exact =
      controller.dimensions?.exactProgressValueAtDetents?.[
        controller.currentSegment[0]
      ];
    controller.onTravelEnd?.();

    if (
      exact !== undefined &&
      !controller.isDestroying &&
      controller.gestures === this
    ) {
      controller.lastProcessedProgress = exact;
      controller.stackingAdapter.updateTravelProgress(exact);
    }
  }

  handleTouchStart(): void {
    if (!this.#disposed) {
      this.#controller.timeoutManager.clear("stuckPosition");
      this.isTouching = true;
    }
  }

  handleTouchEnd(): void {
    if (!this.isTouching) {
      return;
    }
    this.isTouching = false;
    if (!this.#shouldCorrectEdge || !this.#scrollOccurred) {
      return;
    }

    const { timeoutManager } = this.#controller;
    const correct = () => {
      if (
        !this.#disposed &&
        this.#controller.isOpen &&
        this.stuck &&
        this.#shouldCorrectEdge
      ) {
        this.stepToStuckPosition(this.stuck);
      }
    };
    const queueCorrection = () => {
      if (!this.#disposed) {
        timeoutManager.scheduleAnimationFrame("stuckPosition", correct);
      }
    };
    timeoutManager.scheduleNative("stuckPosition", queueCorrection, 80);
  }

  updateStuckPosition(segment: [number, number]): void {
    if (this.#disposed) {
      return;
    }
    const edge = this.#controller.detentManager.determineStuckPosition(segment);
    if (edge === this.stuck) {
      return;
    }

    this.stuck = edge;
    if (edge && this.#shouldCorrectEdge && !this.isTouching) {
      this.stepToStuckPosition(edge);
    }
  }

  stepToStuckPosition(edge: Edge): void {
    this.#controller.animationTravel.stepToStuckPosition(edge);
    if (capabilities.isWebKit) {
      const delay = CSS.supports("overscroll-behavior", "none") ? 1 : 10;
      this.#controller.domAttributes.temporarilyHideOverflow(delay);
    }
    this.#scrollOccurred = false;
  }

  processScrollFrame(): void {
    if (this.#canSample) {
      this.processScrollProgress();
    }
  }

  processScrollProgress(): void {
    const controller = this.#controller;
    const calculator = controller.scrollProgressCalculator;
    const sample = calculator.calculateProgress();
    if (!sample || this.#disposed) {
      return;
    }

    const progress = this.#smoothProgress
      ? calculator.clamp(this.#smoothProgress(sample.clampedProgress))
      : sample.clampedProgress;
    if (!controller.webkitSmallSpacerMode) {
      this.resetWebkitSmallSpacerTransform();
    }
    if (controller.lastProcessedProgress === progress) {
      return;
    }

    controller.lastProcessedProgress = progress;
    const segment = calculator.determineSegment(progress);
    if (segment) {
      controller.setSegment(segment);
    }
    if (!this.isMoving) {
      return;
    }

    if (controller.webkitSmallSpacerMode) {
      this.#updateWebkitSpacer(progress);
      return;
    }

    controller.notifyTravel(progress, segment);
    if (!this.#disposed) {
      controller.aggregatedTravelCallback(
        progress,
        createTweenFunction(progress)
      );
      controller.stackingAdapter.notifyBelowSheets(progress);
    }
  }

  createProgressSmoother(
    initialProgress: number
  ): (progress: number) => number {
    let lastValue = initialProgress;
    let lastDelta = 0;
    return (progress) => {
      let result = progress;
      let delta = lastValue - progress;
      if (
        this.isTouching &&
        (delta === 0 || Math.abs(delta) < Math.abs(lastDelta / 2))
      ) {
        result = lastValue - lastDelta / 2;
        delta = lastValue - result;
      }
      if (Math.abs(delta) >= 0.1 && Math.abs(delta) < 0.35) {
        delta = Math.sign(delta) * 0.1;
        result = lastValue - delta;
      }
      lastValue = progress <= 0 ? 0 : result;
      lastDelta = delta;
      return lastValue;
    };
  }

  resetWebkitSmallSpacerTransform(): void {
    if (this.#webkitSpacerApplied) {
      this.#controller.contentWrapper?.style.removeProperty("transform");
      this.#webkitSpacerApplied = false;
    }
  }

  /** Release input before reusing the controller for a new presentation. */
  dispose(): void {
    if (this.#disposed) {
      return;
    }

    this.#disposed = true;
    this.#cancelPaint();
    this.#controller.timeoutManager.clear("scrollEnd");
    this.#controller.timeoutManager.clear("stuckPosition");
    this.resetWebkitSmallSpacerTransform();
    this.isReadyToStep = false;
    this.isMoving = false;
    this.isTouching = false;
    this.isScrolling = false;
    this.stuck = null;
    this.endSwipe();
  }

  #cancelPaint(): void {
    if (this.#pendingRender) {
      cancel(this.#pendingRender);
      this.#pendingRender = null;
    }
    this.#controller.timeoutManager.clear("scrollPaint");
  }

  #settle(): void {
    const controller = this.#controller;
    if (this.#disposed || !controller.isOpen) {
      return;
    }

    this.isMoving = false;
    const progress = controller.lastProcessedProgress;
    const detents = controller.dimensions?.progressValueAtDetents;
    if (
      progress === null ||
      !detents?.some(({ exact }) => Math.abs(progress - exact) < 0.01)
    ) {
      return;
    }

    this.endScroll();
    this.endSwipe();
    if (!this.#disposed && controller.isOpen && !controller.isStepping) {
      controller.updateTravelStatus("idleInside");
    }
  }

  #updateWebkitSpacer(progress: number): void {
    if (progress > 0 && progress < 1 && !this.#webkitSpacerApplied) {
      const { contentWrapper, tracks } = this.#controller;
      const transform = WEBKIT_SMALL_SPACER_TRANSFORMS[tracks];
      if (transform && contentWrapper) {
        contentWrapper.style.setProperty("transform", transform);
        this.#webkitSpacerApplied = true;
      }
    } else if (progress > 1 || progress <= 0) {
      this.resetWebkitSmallSpacerTransform();
    }
  }
}
