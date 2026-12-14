import { capabilities } from "discourse/services/capabilities";
import type { Placement, SnapOutAcceleration, Track } from "./types.ts";

interface Elements {
  view: HTMLElement;
  content: HTMLElement;
  scrollContainer: HTMLElement;
  detentMarkers: HTMLElement[];
}

interface Options {
  swipeOutDisabledWithDetent?: boolean;
  edgeAlignedNoOvershoot?: boolean;
  snapOutAcceleration?: SnapOutAcceleration;
  snapToEndDetentsAcceleration?: "auto" | boolean | null;
  webkitSmallSpacerMode?: boolean;
}

interface Axes {
  travelProp: string;
  crossProp: string;
}

interface Context extends Axes {
  contentPlacement: Placement;
  isCenteredTrack: boolean;
  swipeOutDisabledWithDetent: boolean;
  edgePadding: number;
  snapOutAcceleration: SnapOutAcceleration;
  webkitSmallSpacerMode: boolean;
}

type Measurement = ReturnType<typeof measureElement>;
type TravelSize = Pick<Measurement, "travelAxis">;
type Marker = Measurement & { accumulatedOffsets: TravelSize };

interface Measurements {
  webkitSmallSpacerMode: boolean;
  view: Measurement;
  scroll: Measurement;
  content: Measurement;
  detentMarkers: Marker[];
  progressValueAtDetents: { before: number; exact: number; after: number }[];
  exactProgressValueAtDetents: number[];
}

interface Spacers {
  frontSpacer: TravelSize;
  backSpacer: TravelSize;
  snapOutAccelerator: TravelSize;
}

/** Layout measurements, snap positions and spacers for one travel axis. */
export type Dimensions = Measurements & Spacers;

const PROGRESS_TOLERANCE = 2.1;
const AUTO_EDGE_PADDING = 10;
const CHROMIUM_THRESHOLD = 1440;
const WEBKIT_MOBILE_THRESHOLD = 716;

export function getEdgePadding({
  edgeAlignedNoOvershoot,
  snapToEndDetentsAcceleration,
}: Pick<Options, "edgeAlignedNoOvershoot" | "snapToEndDetentsAcceleration">) {
  if (!edgeAlignedNoOvershoot) {
    return 0;
  }
  return snapToEndDetentsAcceleration === "auto" ? AUTO_EDGE_PADDING : 1;
}

function createDimensionValue(size: number) {
  return {
    px: `${size}px`,
    unitless: size,
    unitlessRoundedDown: Math.floor(size),
  };
}

function measureElement(element: Element, { travelProp, crossProp }: Axes) {
  const style = window.getComputedStyle(element);
  const measure = (property: string) => {
    const px = style.getPropertyValue(property);
    return {
      px,
      unitless: parseFloat(px),
      unitlessRoundedDown: parseInt(px, 10),
    };
  };

  return {
    travelAxis: measure(travelProp),
    crossAxis: measure(crossProp),
  };
}

export default class DimensionCalculator {
  elements;

  constructor(elements: Elements) {
    this.elements = elements;
  }

  calculateDimensions(
    track: Track,
    contentPlacement: Placement,
    options: Options = {}
  ): Dimensions {
    const context = this.#buildContext(track, contentPlacement, options);
    const view = measureElement(this.elements.view, context);
    const content = measureElement(this.elements.content, context);
    const contentSize = content.travelAxis.unitless;
    const detentMarkers = this.#calculateDetentMarkerDimensions(
      context,
      contentSize
    );
    const progressValueAtDetents = this.#calculateProgressAtDetents(
      detentMarkers,
      contentSize
    );
    const dimensions = {
      webkitSmallSpacerMode: context.webkitSmallSpacerMode,
      view,
      scroll: view,
      content,
      detentMarkers,
      progressValueAtDetents,
      exactProgressValueAtDetents: progressValueAtDetents.map(
        ({ exact }) => exact
      ),
    };

    this.#calculateDerivedDimensions(dimensions, context);
    this.#applyVariables(dimensions);

    return dimensions;
  }

  #buildContext(
    track: Track,
    contentPlacement: Placement,
    options: Options
  ): Context {
    const isHorizontal =
      track === "right" || track === "left" || track === "horizontal";
    const isCenteredTrack = track === "horizontal" || track === "vertical";

    const {
      swipeOutDisabledWithDetent = false,
      edgeAlignedNoOvershoot = false,
      snapOutAcceleration = "auto",
      snapToEndDetentsAcceleration = "auto",
      webkitSmallSpacerMode = false,
    } = options;

    return {
      contentPlacement,
      isCenteredTrack,
      travelProp: isHorizontal ? "width" : "height",
      crossProp: isHorizontal ? "height" : "width",
      swipeOutDisabledWithDetent,
      edgePadding: getEdgePadding({
        edgeAlignedNoOvershoot,
        snapToEndDetentsAcceleration,
      }),
      snapOutAcceleration,
      webkitSmallSpacerMode,
    };
  }

  #calculateDetentMarkerDimensions(
    context: Context,
    contentSize: number
  ): Marker[] {
    const { detentMarkers } = this.elements;
    let offset = 0;
    return detentMarkers.map((marker, index) => {
      const dimensions =
        index === detentMarkers.length - 1
          ? {
              travelAxis: createDimensionValue(contentSize - offset),
              crossAxis: createDimensionValue(1),
            }
          : measureElement(marker, context);

      offset += dimensions.travelAxis.unitless;
      return {
        ...dimensions,
        accumulatedOffsets: { travelAxis: createDimensionValue(offset) },
      };
    });
  }

  #calculateProgressAtDetents(
    detentMarkerDimensions: Marker[],
    contentSize: number
  ) {
    const createProgressEntry = (baseOffset: number) => ({
      before: (baseOffset - PROGRESS_TOLERANCE) / contentSize,
      exact: baseOffset / contentSize,
      after: (baseOffset + PROGRESS_TOLERANCE) / contentSize,
    });

    const progressAtDetents = [createProgressEntry(0)];

    detentMarkerDimensions.slice(0, -1).forEach((marker) => {
      const offset = marker.accumulatedOffsets.travelAxis.unitless;
      progressAtDetents.push(createProgressEntry(offset));
    });

    progressAtDetents.push(createProgressEntry(contentSize));

    return progressAtDetents;
  }

  #calculateDerivedDimensions(
    dimensions: Measurements & Partial<Spacers>,
    context: Context
  ): asserts dimensions is Dimensions {
    const viewSize = dimensions.view.travelAxis.unitless;
    const contentSize = dimensions.content.travelAxis.unitless;

    const snapOutAccelerator = this.#calculateSnapOutAccelerator(
      context.snapOutAcceleration,
      viewSize,
      contentSize,
      context.contentPlacement
    );

    const frontSpacerSize = this.#calculateFrontSpacerSize(
      viewSize,
      contentSize,
      snapOutAccelerator,
      dimensions.detentMarkers,
      context
    );

    dimensions.frontSpacer = {
      travelAxis: createDimensionValue(frontSpacerSize),
    };

    const backSpacerSize = this.#calculateBackSpacerSize(
      viewSize,
      contentSize,
      snapOutAccelerator,
      context
    );

    dimensions.backSpacer = {
      travelAxis: createDimensionValue(backSpacerSize),
    };

    dimensions.snapOutAccelerator = {
      travelAxis: createDimensionValue(snapOutAccelerator),
    };
  }

  #applyVariables(dimensions: Dimensions) {
    const { view: viewElement } = this.elements;

    this.#applyViewContentStyles(dimensions, viewElement);

    viewElement.style.setProperty(
      "--d-sheet-front-spacer",
      dimensions.frontSpacer.travelAxis.px
    );

    viewElement.style.setProperty(
      "--d-sheet-back-spacer",
      dimensions.backSpacer.travelAxis.px
    );

    this.#applyDetentAcceleratorStyles(dimensions, viewElement);
  }

  #applyViewContentStyles(dimensions: Dimensions, viewElement: HTMLElement) {
    viewElement.style.setProperty(
      "--d-sheet-view-travel-axis",
      dimensions.view.travelAxis.px
    );
    viewElement.style.setProperty(
      "--d-sheet-view-cross-axis",
      dimensions.view.crossAxis.px
    );
    viewElement.style.setProperty(
      "--d-sheet-content-travel-axis",
      dimensions.content.travelAxis.px
    );
    viewElement.style.setProperty(
      "--d-sheet-content-cross-axis",
      dimensions.content.crossAxis.px
    );
  }

  #applyDetentAcceleratorStyles(
    dimensions: Dimensions,
    viewElement: HTMLElement
  ) {
    if (dimensions.detentMarkers.length > 0) {
      viewElement.style.setProperty(
        "--d-sheet-first-detent-size",
        dimensions.detentMarkers[0].travelAxis.px
      );
    }

    viewElement.style.setProperty(
      "--d-sheet-snap-accelerator",
      dimensions.snapOutAccelerator.travelAxis.px
    );
  }

  #calculateFrontSpacerSize(
    viewSize: number,
    contentSize: number,
    snapOutAccelerator: number,
    detentMarkers: Marker[],
    options: Context
  ) {
    const {
      isCenteredTrack,
      swipeOutDisabledWithDetent,
      edgePadding,
      contentPlacement,
      webkitSmallSpacerMode,
    } = options;

    if (webkitSmallSpacerMode) {
      return isCenteredTrack ? viewSize / 2 + 1 : 1;
    }

    if (swipeOutDisabledWithDetent) {
      const firstDetentSize = detentMarkers[0]?.travelAxis.unitless ?? 0;
      return contentSize - firstDetentSize + edgePadding;
    }

    if (isCenteredTrack) {
      return (
        viewSize / 2 +
        viewSize -
        (viewSize - contentSize) / 2 +
        snapOutAccelerator
      );
    }

    if (contentPlacement === "center") {
      return viewSize - (viewSize - contentSize) / 2 + snapOutAccelerator;
    }

    return contentSize + snapOutAccelerator;
  }

  #calculateBackSpacerSize(
    viewSize: number,
    contentSize: number,
    snapOutAccelerator: number,
    options: Context
  ) {
    const { isCenteredTrack, edgePadding, webkitSmallSpacerMode } = options;

    if (edgePadding > 0) {
      return viewSize + edgePadding;
    }

    if (isCenteredTrack) {
      if (webkitSmallSpacerMode) {
        return viewSize / 2;
      }
      return (
        viewSize / 2 +
        viewSize -
        (viewSize - contentSize) / 2 +
        snapOutAccelerator
      );
    }

    return viewSize;
  }

  #calculateSnapOutAccelerator(
    snapOutAcceleration: SnapOutAcceleration,
    viewSize: number,
    contentSize: number,
    contentPlacement: Placement | "end" = "end"
  ) {
    if (snapOutAcceleration === "auto") {
      const effectiveSize =
        contentPlacement === "center"
          ? contentSize + (viewSize - contentSize) / 2
          : contentSize;

      if (capabilities.isChromium) {
        return effectiveSize <= CHROMIUM_THRESHOLD
          ? 70 + 0.25 * effectiveSize
          : 0.3 * effectiveSize;
      }

      if (capabilities.isWebKit) {
        if (capabilities.isAppleMobile) {
          return effectiveSize <= WEBKIT_MOBILE_THRESHOLD
            ? 15 + 0.1 * effectiveSize
            : 0.12 * effectiveSize;
        }
        return 0.5 * effectiveSize;
      }

      return 10;
    }

    if (typeof snapOutAcceleration === "function") {
      const result = parseInt(snapOutAcceleration(contentSize) as string, 10);
      return result < 1
        ? 1
        : result > contentSize / 2
          ? contentSize / 2
          : result;
    }

    if (snapOutAcceleration === "initial") {
      return 1;
    }

    if (typeof snapOutAcceleration === "number") {
      return Math.max(0, Math.min(snapOutAcceleration, contentSize / 2));
    }

    return 0;
  }
}
