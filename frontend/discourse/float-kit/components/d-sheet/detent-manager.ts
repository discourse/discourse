import { cached } from "@glimmer/tracking";
import type Controller from "./controller.ts";

export default class DetentManager {
  controller;

  constructor(controller: Controller) {
    this.controller = controller;
  }

  @cached
  get effectiveDetents() {
    const config = this.controller.detentsConfig;

    if (!config) {
      return ["var(--d-sheet-content-travel-axis)"];
    }

    if (typeof config === "string") {
      return [config, "var(--d-sheet-content-travel-axis)"];
    }

    return [...config, "var(--d-sheet-content-travel-axis)"];
  }

  get maxDetent() {
    return this.effectiveDetents.length;
  }

  calculateStep(
    direction: "up" | "down" = "up",
    targetDetent: number | null = null
  ): number | null {
    const { activeDetent } = this.controller;
    const detentCount = this.maxDetent;

    let resolvedDetent = targetDetent;

    if (resolvedDetent === null) {
      if (direction === "up") {
        resolvedDetent = activeDetent < detentCount ? activeDetent + 1 : 1;
      } else {
        resolvedDetent = activeDetent > 1 ? activeDetent - 1 : detentCount;
      }
    }

    if (resolvedDetent === 0 || resolvedDetent === activeDetent) {
      return null;
    }

    return resolvedDetent;
  }

  isValidDetent(detent: number | undefined): detent is number {
    return (
      detent !== undefined &&
      Number.isInteger(detent) &&
      detent >= 1 &&
      detent <= this.maxDetent &&
      detent !== this.controller.activeDetent
    );
  }

  determineStuckPosition([start, end]: readonly number[]) {
    if (start !== end) {
      return null;
    }

    if (start === 1 && this.controller.edgeAlignedNoOvershoot) {
      return "back";
    }

    return start === this.maxDetent ? "front" : null;
  }
}
