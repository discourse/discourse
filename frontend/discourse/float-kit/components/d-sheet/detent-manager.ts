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

  calculateStep(direction: "up" | "down"): number {
    const { activeDetent } = this.controller;
    if (direction === "up") {
      return activeDetent < this.maxDetent ? activeDetent + 1 : 1;
    }

    return activeDetent > 1 ? activeDetent - 1 : this.maxDetent;
  }

  isValidDetent(detent: number) {
    return (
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
