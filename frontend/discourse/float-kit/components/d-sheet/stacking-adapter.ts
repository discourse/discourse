import type Controller from "./controller.ts";
import { notifySheetsBelow } from "./travel.ts";

/** A stack outlet and the sheets beneath the moving sheet share this interface. */
export type StackLayer = Pick<
  Controller,
  "stackingAnimations" | "aggregatedStackingCallback"
> & { travelProgress?: number };

export default class StackingAdapter {
  #controller;

  constructor(controller: Controller) {
    this.#controller = controller;
  }

  get #registry() {
    return this.#controller.stackId
      ? this.#controller.sheetStackRegistry
      : null;
  }

  get #stack() {
    return this.#registry?.stacks.get(this.#controller.stackId);
  }

  get depth() {
    const sheets = this.#stack?.sheets;
    const index = sheets?.indexOf(this.#controller) ?? -1;
    return index === -1 ? -1 : sheets!.length - 1 - index;
  }

  get isFront() {
    return !this.#stack || this.depth === 0;
  }

  get below(): StackLayer[] {
    const stack = this.#stack;
    const index = stack?.sheets.indexOf(this.#controller) ?? -1;
    return index === -1 ? [] : [stack!, ...stack!.sheets.slice(0, index)];
  }

  get coveredStaging() {
    if (this.depth > 0) {
      const top = this.#stack!.sheets.at(-1)!;
      if (top.phase === "mounting" || top.phase === "opening") {
        return "going-down";
      }
      if (top.phase === "closing") {
        return "going-up";
      }
    }
    return "none";
  }

  get isAnimating() {
    return this.#registry?.isAnimating(this.#controller.stackId!) ?? false;
  }

  startOpening() {
    this.#registry?.activate(this.#controller);
  }

  settle() {
    this.#registry?.flushPendingOpens(this.#controller.stackId!);
  }

  finishClosing() {
    this.#registry?.deactivate(this.#controller);
  }

  release() {
    this.#registry?.unregisterSheetFromStack(this.#controller);
  }

  notifyBelowSheets(progress: number) {
    notifySheetsBelow(this.below, progress);
  }

  updateTravelProgress(progress: number) {
    this.#controller.travelProgress = progress;
  }
}
