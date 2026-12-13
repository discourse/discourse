import { untrack } from "@glimmer/validator";
import { guidFor } from "@ember/object/internals";
import { trackedMap } from "@ember/reactive/collections";
import Service from "@ember/service";
import { EVENTS } from "discourse/float-kit/components/d-sheet/state-machine-events";

export default class SheetStackRegistry extends Service {
  stacks = trackedMap();
  stackSheets = trackedMap();
  stackingCounts = trackedMap();
  stackStagingData = trackedMap();

  registerStack(stack) {
    const id = stack.id || guidFor(stack);

    if (untrack(() => this.stacks.get(id))) {
      this.updateBelowSheetsInStack(id);
      return id;
    }

    const stackObject = {
      ...stack,
      id,
      stackingAnimations: [],
      aggregatedStackingCallback(progress, tween) {
        for (const animation of this.stackingAnimations) {
          animation.callback(progress, tween);
        }
      },
      selfAndAboveTravelProgressSum: [],
    };

    this.stacks.set(id, stackObject);
    this.stackSheets.set(id, []);
    this.stackStagingData.set(id, trackedMap());
    return id;
  }

  unregisterStack(stackId) {
    this.removeAllOutletPersistedStyles(stackId);
    this.stacks.delete(stackId);
    this.stackSheets.delete(stackId);
    this.stackingCounts.delete(stackId);
    this.stackStagingData.delete(stackId);
  }

  registerStackingAnimation(stackId, animation) {
    const stack = this.stacks.get(stackId);

    if (!stack) {
      return () => {};
    }

    stack.stackingAnimations.push(animation);

    return () => {
      const index = stack.stackingAnimations.indexOf(animation);
      if (index !== -1) {
        stack.stackingAnimations.splice(index, 1);
      }
    };
  }

  removeAllOutletPersistedStyles(stackId) {
    const stack = this.stacks.get(stackId);

    for (const animation of stack?.stackingAnimations ?? []) {
      animation.restorePersistedStyles?.();
    }
  }

  registerSheetWithStack(stackId, controller) {
    const sheets = this.stackSheets.get(stackId);
    if (!sheets) {
      // eslint-disable-next-line no-console
      console.warn(
        `[SheetStackRegistry] Stack ${stackId} not found when registering sheet`
      );
      return;
    }

    sheets.push(controller);
    controller.stackId = stackId;
    controller.stackingIndex = -1;

    this.updateBelowSheetsInStack(stackId);
  }

  reparentSheet(stackId, controller) {
    if (
      !stackId ||
      !controller ||
      controller.stackId === stackId ||
      !this.stackSheets.has(stackId)
    ) {
      return false;
    }

    this.unregisterSheetFromStack(controller);
    // Sheets above this one stay in the old stack.
    for (let depth = controller.coveredCount; depth > 0; depth--) {
      this.#uncoverSheet(controller);
    }
    this.registerSheetWithStack(stackId, controller);
    this.updateSheetStagingInStack(
      stackId,
      controller.id,
      controller.state.staging.current
    );

    controller.stackingAdapter.handleTravelStatusChange(
      controller.travelStatus
    );
    if (controller.travelStatus !== "idleOutside") {
      controller.stackingAdapter.notifyParentOfOpening(true);
    }

    return true;
  }

  unregisterSheetFromStack(controller) {
    const { stackId } = controller;
    if (!stackId) {
      return;
    }

    this.removeSheetStagingFromStack(stackId, controller.id);
    controller.stackingAdapter.releaseStackingCount();

    const sheets = this.stackSheets.get(stackId);
    const index = sheets?.indexOf(controller) ?? -1;
    if (index !== -1) {
      if (!controller.state.position.isOut || controller.state.staging.isOpen) {
        this.uncoverSheetsBelow(controller);
      }
      sheets.splice(index, 1);
      this.updateBelowSheetsInStack(stackId);
    }

    controller.stackId = null;
    controller.stackingIndex = -1;
    controller.belowSheetsInStack = [];
  }

  updateBelowSheetsInStack(stackId) {
    const sheets = this.stackSheets.get(stackId);
    if (!sheets) {
      return;
    }

    const stack = this.stacks.get(stackId);
    sheets.forEach((sheet) => {
      const sheetsBelow = sheets.filter(
        (s) => s.stackingIndex > sheet.stackingIndex
      );

      if (stack) {
        sheetsBelow.unshift(stack);
      }

      sheet.belowSheetsInStack = sheetsBelow;
    });

    this.updateSelfAndAboveTravelProgressSumInStack(stackId);
  }

  updateSelfAndAboveTravelProgressSumInStack(stackId) {
    const sheets = this.stackSheets.get(stackId);
    if (!sheets) {
      return;
    }

    const sortedSheets = [...sheets].sort(
      (a, b) => b.stackingIndex - a.stackingIndex
    );

    const stack = this.stacks.get(stackId);
    if (stack) {
      sortedSheets.unshift(stack);
    }

    const totalCount = sortedSheets.length;

    for (let sheetIndex = 0; sheetIndex < totalCount; sheetIndex++) {
      const sheet = sortedSheets[sheetIndex];
      const progressSums = new Array(totalCount).fill(0);
      let cumulativeProgress = 0;

      for (
        let aboveIndex = sheetIndex + 1;
        aboveIndex < totalCount;
        aboveIndex++
      ) {
        cumulativeProgress += sortedSheets[aboveIndex].travelProgress || 0;
        progressSums[aboveIndex] = cumulativeProgress;
      }

      sheet.selfAndAboveTravelProgressSum = progressSums;
    }
  }

  updateSheetTravelProgress(controller, progress) {
    if (!controller?.stackId) {
      return;
    }

    controller.travelProgress = progress;
    this.updateSelfAndAboveTravelProgressSumInStack(controller.stackId);
  }

  getTopmostSheetInStack(stackId) {
    return this.stackSheets.get(stackId)?.at(-1) ?? null;
  }

  sendToSheetsBelow(controller, message) {
    for (const sheet of this.#sheetsBelow(controller)) {
      sheet.sendToPositionMachine(message);
    }
  }

  uncoverSheetsBelow(controller) {
    for (const sheet of this.#sheetsBelow(controller)) {
      this.#uncoverSheet(sheet);
    }
  }

  incrementStackingCount(stackId) {
    const currentCount = this.stackingCounts.get(stackId) || 0;
    const newCount = currentCount + 1;
    this.stackingCounts.set(stackId, newCount);
    return newCount;
  }

  decrementStackingCount(stackId) {
    const currentCount = this.stackingCounts.get(stackId);
    if (!currentCount) {
      return 0;
    }

    const newCount = currentCount - 1;
    this.stackingCounts.set(stackId, newCount);
    if (newCount === 0) {
      this.removeAllOutletPersistedStyles(stackId);
    }
    return newCount;
  }

  updateSheetStagingInStack(stackId, sheetId, staging) {
    this.stackStagingData.get(stackId)?.set(sheetId, staging);
  }

  removeSheetStagingFromStack(stackId, sheetId) {
    this.stackStagingData.get(stackId)?.delete(sheetId);
  }

  getMergedStagingForStack(stackId) {
    for (const staging of this.stackStagingData.get(stackId)?.values() ?? []) {
      if (staging !== "none") {
        return "not-none";
      }
    }

    return "none";
  }

  updateSheetStackingIndex(controller, stackingIndex) {
    if (!controller?.stackId) {
      return;
    }

    controller.stackingIndex = stackingIndex;
    this.updateBelowSheetsInStack(controller.stackId);
  }

  #sheetsBelow(controller) {
    const sheets = this.stackSheets.get(controller.stackId);
    const index = sheets?.indexOf(controller) ?? -1;
    return index > 0 ? sheets.slice(0, index) : [];
  }

  #uncoverSheet(sheet) {
    const { position } = sheet.state;
    if (position.matches("covered.status:going-up")) {
      sheet.sendToPositionMachine(EVENTS.NEXT);
      return;
    }

    if (position.matches("covered.status:going-down")) {
      sheet.sendToPositionMachine(EVENTS.NEXT);
    }

    if (position.isCoveredIdle) {
      sheet.sendToPositionMachine(EVENTS.GO_UP);
    }
  }
}
