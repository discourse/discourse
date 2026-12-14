import type Controller from "./controller.ts";
import { centeredTravelSize, getEdgePadding } from "./dimensions-calculator.ts";

export default class ScrollProgressCalculator {
  #controller;

  constructor(controller: Controller) {
    this.#controller = controller;
  }

  calculateProgress() {
    const { scrollContainer, dimensions } = this.#controller;
    if (
      !scrollContainer ||
      !dimensions ||
      dimensions.content.travelAxis.unitless === 0
    ) {
      return null;
    }

    const rawProgress = this.#rawProgress(scrollContainer, dimensions);
    return { rawProgress, clampedProgress: this.clamp(rawProgress) };
  }

  clamp(progress: number) {
    const { edgeAlignedNoOvershoot, swipeOutDisabledWithDetent, dimensions } =
      this.#controller;
    const min =
      edgeAlignedNoOvershoot && swipeOutDisabledWithDetent
        ? (dimensions?.progressValueAtDetents?.[1]?.exact ?? 0)
        : 0;
    const max = edgeAlignedNoOvershoot ? 1 : 10;
    return Math.max(min, Math.min(max, progress));
  }

  determineSegment(progress: number): [number, number] | null {
    const detents = this.#controller.dimensions?.progressValueAtDetents;

    if (!detents) {
      return null;
    }

    if (progress <= 0) {
      return [0, 0];
    }

    const n = detents.length;
    for (let i = 0; i < n; i++) {
      const { before, after } = detents[i];

      if (progress > after && i + 1 < n && progress < detents[i + 1].before) {
        return [i, i + 1];
      }

      if (progress > before && progress < after) {
        return [i, i];
      }
    }

    return null;
  }

  #rawProgress(
    scrollContainer: HTMLElement,
    dimensions: NonNullable<Controller["dimensions"]>
  ) {
    const { tracks, contentPlacement, swipeOutDisabledWithDetent } =
      this.#controller;
    const isHorizontal =
      tracks === "left" || tracks === "right" || tracks === "horizontal";
    const scrollPosition = isHorizontal
      ? scrollContainer.scrollLeft
      : scrollContainer.scrollTop;

    const contentSize = dimensions.content?.travelAxis?.unitless ?? 1;
    const scrollSize = dimensions.scroll?.travelAxis?.unitless ?? contentSize;

    const snapAccelerator =
      dimensions.snapOutAccelerator?.travelAxis?.unitless ?? 0;
    const centeredSize = centeredTravelSize(scrollSize, contentSize);

    if (tracks === "horizontal" || tracks === "vertical") {
      const restingPosition = dimensions.webkitSmallSpacerMode
        ? 0
        : snapAccelerator + centeredSize;
      return Math.max(
        1 - Math.abs(scrollPosition - restingPosition) / centeredSize,
        0
      );
    }

    const isTopOrLeft = tracks === "top" || tracks === "left";
    if (dimensions.webkitSmallSpacerMode) {
      return isTopOrLeft
        ? 1 - scrollPosition / contentSize
        : 1 + scrollPosition / contentSize;
    }

    const edgePadding = getEdgePadding(this.#controller);
    const travelSize =
      contentPlacement === "center" ? centeredSize : contentSize;
    if (isTopOrLeft) {
      return (travelSize + edgePadding - scrollPosition) / travelSize;
    }

    if (contentPlacement !== "center" && swipeOutDisabledWithDetent) {
      const firstDetentSize =
        dimensions.detentMarkers?.[0]?.travelAxis?.unitless ?? 0;
      return (scrollPosition + (firstDetentSize - edgePadding)) / travelSize;
    }

    return (scrollPosition - snapAccelerator) / travelSize;
  }
}
