import { next, schedule, scheduleOnce } from "@ember/runloop";
import type Controller from "./controller.ts";
import DimensionCalculator, {
  type Dimensions,
} from "./dimensions-calculator.ts";
import { resolveTravelTrack } from "./travel.ts";
import type { Track } from "./types.ts";

function closestDetentToProgress(progress: number, dimensions: Dimensions) {
  const progressValues = dimensions.exactProgressValueAtDetents;
  let closestIndex = 0;

  for (let index = 1; index < progressValues.length; index++) {
    if (
      Math.abs(progressValues[index] - progress) <
      Math.abs(progressValues[closestIndex] - progress)
    ) {
      closestIndex = index;
    }
  }

  return closestIndex;
}

/** Measures a sheet after its view, content and detent markers have rendered. */
export default class SheetLayout {
  readonly #sheet;
  #dimensionsTrack: Track | null = null;
  #pendingResizeProgress: number | null = null;
  #renderConfigurationPending = false;
  readonly #pending = new Set<() => void>();

  constructor(sheet: Controller) {
    this.#sheet = sheet;
  }

  get #restingProgress() {
    const { dimensions, currentSegment } = this.#sheet;
    const values = dimensions?.progressValueAtDetents;
    return values?.length ? (values[currentSegment[1]]?.exact ?? 1) : 0;
  }

  resetProgress() {
    this.#pendingResizeProgress = null;
  }

  invalidate() {
    const sheet = this.#sheet;
    if (sheet.dimensions) {
      this.#pendingResizeProgress ??= this.#restingProgress;
    }

    sheet.cleanupIntersectionObserver();
    sheet.observerManager.resetResizeObservationCycle();
    sheet.dimensions = null;

    if (this.#pendingResizeProgress !== null) {
      this.#scheduleMeasurement(this.#refresh);
    }
  }

  /** Render the new configuration before measuring its effect on the DOM. */
  configurationChanged() {
    this.#renderConfigurationPending = true;
    scheduleOnce("afterRender", this, this.#render);
    this.#scheduleMeasurement(this.#refresh);
  }

  scheduleTrackCheck() {
    this.#scheduleMeasurement(this.recalculateForCurrentTrack);
  }

  recalculateForCurrentTrack() {
    const sheet = this.#sheet;
    if (
      sheet.isPresented &&
      sheet.dimensions &&
      this.#dimensionsTrack !== sheet.tracks
    ) {
      this.resize();
    }
  }

  measureIfReady() {
    const sheet = this.#sheet;
    if (this.#renderConfigurationPending || !sheet.session) {
      return;
    }

    if (this.#pendingResizeProgress !== null) {
      this.resize();
    } else if (!sheet.dimensions) {
      sheet.dimensions = this.#calculateDimensions();
      this.setInitialScrollPosition();
    }
    sheet.session.elementsRegistered();
  }

  setInitialScrollPosition() {
    const sheet = this.#sheet;
    if (!sheet.scrollContainer || !sheet.dimensions) {
      return;
    }

    const configuredEnteringTrack =
      sheet.staging === "opening"
        ? sheet.animationTravel.trackFor("entering")
        : undefined;
    const enteringTrack = resolveTravelTrack(
      configuredEnteringTrack,
      sheet.tracks
    );
    const isHorizontal = enteringTrack === "left" || enteringTrack === "right";
    const isBackTrack = enteringTrack === "bottom" || enteringTrack === "right";

    if (isHorizontal) {
      sheet.scrollContainer.scrollLeft = isBackTrack
        ? 0
        : sheet.scrollContainer.scrollWidth;
    } else {
      sheet.scrollContainer.scrollTop = isBackTrack
        ? 0
        : sheet.scrollContainer.scrollHeight;
    }
  }

  observe() {
    const sheet = this.#sheet;
    sheet.observerManager.setupResizeObserver({
      onInitialContentResize: () => {
        if (sheet.isPresented && sheet.dimensions) {
          this.resize({
            correctScrollPosition: false,
          });
        } else {
          this.measureIfReady();
        }
      },
      onResize: () => {
        if (sheet.isPresented && sheet.dimensions) {
          this.resize();
        }
      },
    });
  }

  resize({ correctScrollPosition = true } = {}) {
    const sheet = this.#sheet;
    const dimensions = this.#calculateDimensions();
    if (!dimensions) {
      return;
    }

    const previousProgress =
      this.#pendingResizeProgress ?? this.#restingProgress;
    const destinationDetent = closestDetentToProgress(
      previousProgress,
      dimensions
    );

    this.#pendingResizeProgress = null;
    sheet.dimensions = dimensions;
    sheet.setSegment([destinationDetent, destinationDetent]);

    sheet.lastProcessedProgress =
      dimensions.exactProgressValueAtDetents[destinationDetent];

    if (
      correctScrollPosition &&
      destinationDetent > 0 &&
      sheet.isOpen &&
      !sheet.isStepping
    ) {
      sheet.animationTravel.recalculateAndTravel(destinationDetent);
    }

    if (!sheet.isOpen) {
      return;
    }

    if (sheet.swipeDisabled || sheet.swipeOutDisabledWithDetent) {
      sheet.cleanupIntersectionObserver();
    } else {
      sheet.setupIntersectionObserver();
    }
  }

  #render() {
    const sheet = this.#sheet;
    if (!sheet.isDestroying && !sheet.isDestroyed) {
      sheet.configurationVersion++;
    }
  }

  #refresh() {
    this.#renderConfigurationPending = false;
    this.measureIfReady();
  }

  #scheduleMeasurement(measure: () => void) {
    if (this.#pending.has(measure)) {
      return;
    }
    this.#pending.add(measure);
    next(() => {
      schedule("afterRender", () => {
        this.#pending.delete(measure);
        if (!this.#sheet.isDestroying && !this.#sheet.isDestroyed) {
          measure.call(this);
        }
      });
    });
  }

  #calculateDimensions() {
    const sheet = this.#sheet;
    const { view, content } = sheet;
    if (!view || !content || !sheet.scrollContainer) {
      return null;
    }

    const detentMarkers = [];
    for (let index = 0; index < sheet.detents.length; index++) {
      const marker = sheet.detentMarkers[index];
      if (!marker?.isConnected) {
        return null;
      }
      detentMarkers.push(marker);
    }

    const tracks = sheet.tracks;
    const calculator = new DimensionCalculator({
      view,
      content,
      detentMarkers,
    });
    const dimensions = calculator.calculateDimensions(
      tracks,
      sheet.contentPlacement,
      {
        swipeOutDisabledWithDetent: sheet.swipeOutDisabledWithDetent,
        snapOutAcceleration: sheet.snapOutAcceleration,
        snapToEndDetentsAcceleration: sheet.snapToEndDetentsAcceleration,
        edgeAlignedNoOvershoot: sheet.edgeAlignedNoOvershoot,
        webkitSmallSpacerMode: sheet.webkitSmallSpacerMode,
      }
    );

    this.#dimensionsTrack = tracks;
    return dimensions;
  }
}
