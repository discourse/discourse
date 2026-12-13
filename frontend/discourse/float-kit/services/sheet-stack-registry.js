import { untrack } from "@glimmer/validator";
import { guidFor } from "@ember/object/internals";
import {
  trackedArray,
  trackedMap,
  trackedSet,
} from "@ember/reactive/collections";
import Service, { service } from "@ember/service";

function isMoving(sheet) {
  return sheet.phase !== "open" || sheet.isStepping;
}

export default class SheetStackRegistry extends Service {
  @service sheetLayerStore;

  stacks = trackedMap();

  registerStack(stack) {
    const id = stack.id || guidFor(stack);
    if (untrack(() => this.stacks.has(id))) {
      return id;
    }

    this.stacks.set(id, {
      ...stack,
      id,
      sheets: trackedArray(),
      mounted: trackedSet(),
      pendingOpens: new Set(),
      stackingAnimations: [],
      aggregatedStackingCallback(progress, tween) {
        for (const animation of this.stackingAnimations) {
          animation.callback(progress, tween);
        }
      },
    });
    return id;
  }

  unregisterStack(stackId) {
    const stack = this.stacks.get(stackId);
    if (stack) {
      stack.pendingOpens.clear();
      for (const sheet of stack.mounted) {
        sheet.stackId = null;
      }
      this.#restoreOutletStyles(stack);
      this.stacks.delete(stackId);
    }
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

  hasMountedSheets(stackId) {
    return Boolean(this.stacks.get(stackId)?.mounted.size);
  }

  registerSheetWithStack(stackId, controller) {
    const stack = this.stacks.get(stackId);
    if (!stack) {
      // eslint-disable-next-line no-console
      console.warn(
        `[SheetStackRegistry] Stack ${stackId} not found when registering sheet`
      );
      return;
    }

    stack.mounted.add(controller);
    controller.stackId = stackId;
  }

  unregisterSheetFromStack(controller) {
    const stack = this.stacks.get(controller.stackId);
    controller.stackId = null;
    if (!stack?.mounted.delete(controller)) {
      return;
    }

    if (!stack.mounted.size) {
      this.#restoreOutletStyles(stack);
    }
    this.#removeSheet(stack, controller);
  }

  reparentSheet(stackId, controller) {
    if (
      !controller ||
      controller.stackId === stackId ||
      !this.stacks.has(stackId)
    ) {
      return false;
    }

    this.unregisterSheetFromStack(controller);
    this.registerSheetWithStack(stackId, controller);
    const siblings = this.sheetsFor(stackId);
    const index = this.sheetLayerStore.getStackInsertionIndex(
      controller,
      siblings
    );
    siblings.splice(index, 0, controller);
    return true;
  }

  activate(controller) {
    const stack = this.stacks.get(controller.stackId);
    if (stack && !stack.sheets.includes(controller)) {
      stack.sheets.push(controller);
    }
  }

  deactivate(controller) {
    // Retained views still own outlet styles, but no longer cover their parent.
    const stack = this.stacks.get(controller.stackId);
    if (stack) {
      this.#removeSheet(stack, controller);
    }
  }

  sheetsFor(stackId) {
    return this.stacks.get(stackId)?.sheets ?? [];
  }

  getTopmostSheetInStack(stackId) {
    return this.sheetsFor(stackId).at(-1) ?? null;
  }

  isAnimating(stackId) {
    return this.sheetsFor(stackId).some(isMoving);
  }

  whenReady(stackId, callback) {
    const stack = this.stacks.get(stackId);
    if (!stack) {
      callback();
      return null;
    }

    const request = { callback };
    stack.pendingOpens.add(request);
    this.flushPendingOpens(stackId);
    return stack.pendingOpens.has(request)
      ? () => stack.pendingOpens.delete(request)
      : null;
  }

  flushPendingOpens(stackId) {
    const stack = this.stacks.get(stackId);
    if (!stack) {
      return;
    }

    for (const request of stack.pendingOpens) {
      // Each callback can mount a new top sheet before the next request.
      const top = stack.sheets.at(-1);
      if (top && isMoving(top)) {
        break;
      }
      stack.pendingOpens.delete(request);
      request.callback();
    }
  }

  #removeSheet(stack, controller) {
    const index = stack.sheets.indexOf(controller);
    if (index !== -1) {
      stack.sheets.splice(index, 1);
      this.flushPendingOpens(stack.id);
    }
  }

  #restoreOutletStyles(stack) {
    for (const animation of stack.stackingAnimations) {
      animation.restorePersistedStyles?.();
    }
  }
}
