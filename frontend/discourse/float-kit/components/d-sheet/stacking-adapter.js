import { EVENTS } from "./state-machine-events.js";
import { notifySheetsBelow } from "./travel.js";

export default class StackingAdapter {
  #countedInStack = false;

  constructor(controller) {
    this.controller = controller;
  }

  get registry() {
    return this.controller.sheetStackRegistry;
  }

  get stackId() {
    return this.controller.stackId;
  }

  get isStackEnabled() {
    return Boolean(this.stackId && this.registry);
  }

  handleTravelStatusChange(status) {
    if (!this.isStackEnabled) {
      return;
    }

    if (!this.#countedInStack && status !== "idleOutside") {
      this.#countedInStack = true;
      this.registry.incrementStackingCount(this.stackId);
    } else if (this.#countedInStack && status === "idleOutside") {
      this.releaseStackingCount();
    }

    if (status === "idleInside" || status === "idleOutside") {
      this.updateStackingIndexWithPositionValue();
    }
  }

  releaseStackingCount() {
    if (!this.#countedInStack) {
      return;
    }

    if (this.isStackEnabled) {
      this.registry.decrementStackingCount(this.stackId);
    }

    this.#countedInStack = false;
  }

  notifyParentOfOpening(skipOpening = false) {
    if (!this.isStackEnabled) {
      return;
    }

    this.registry.sendToSheetsBelow(this.controller, {
      type: EVENTS.READY_TO_GO_DOWN,
      skipOpening,
    });
    this.updateStackingIndexWithPositionValue();
  }

  notifyParentOfClosing() {
    if (this.isStackEnabled) {
      this.registry.sendToSheetsBelow(this.controller, EVENTS.READY_TO_GO_UP);
    }
  }

  notifyParentOfClosingImmediate() {
    if (!this.isStackEnabled) {
      return;
    }

    this.registry.uncoverSheetsBelow(this.controller);
    this.updateStackingIndexWithPositionValue();
  }

  updateTravelProgress(progress) {
    if (!this.isStackEnabled) {
      return;
    }

    this.registry.updateSheetTravelProgress(this.controller, progress);
  }

  notifyBelowSheets(progress) {
    notifySheetsBelow(this.controller.belowSheetsInStack, progress);
  }

  notifyParentPositionMachineNext() {
    if (this.isStackEnabled) {
      this.registry.sendToSheetsBelow(this.controller, EVENTS.NEXT);
      this.updateStackingIndexWithPositionValue();
    }
  }

  updateStagingInStack(staging) {
    if (!this.isStackEnabled) {
      return;
    }

    this.registry.updateSheetStagingInStack(
      this.stackId,
      this.controller.id,
      staging
    );
  }

  removeStagingFromStack() {
    if (!this.isStackEnabled) {
      return;
    }

    this.registry.removeSheetStagingFromStack(this.stackId, this.controller.id);
  }

  getMergedStaging() {
    if (!this.isStackEnabled) {
      return "none";
    }

    return this.registry.getMergedStagingForStack(this.stackId);
  }

  updateStackingIndexWithPositionValue() {
    if (!this.isStackEnabled) {
      return;
    }

    const outOffset = this.controller.state?.position?.isOut ? 1 : 0;

    this.registry.updateSheetStackingIndex(
      this.controller,
      this.controller.coveredCount - outOffset
    );
  }
}
