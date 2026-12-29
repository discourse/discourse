import { untrack } from "@glimmer/validator";
import { guidFor } from "@ember/object/internals";
import {
  trackedArray,
  trackedMap,
  trackedSet,
} from "@ember/reactive/collections";
import Service, { service } from "@ember/service";
import type Controller from "discourse/float-kit/components/d-sheet/controller";
import { registerOutletAnimation } from "discourse/float-kit/components/d-sheet/outlet-animation-config";
import type {
  AnimationFrame,
  AnimationRegistration,
} from "discourse/float-kit/components/d-sheet/types";
import type SheetLayerStoreService from "discourse/float-kit/services/sheet-layer-store";

interface Stack {
  id: string;
  owner: object;
  sheets: Controller[];
  mounted: Set<Controller>;
  pendingOpens: Set<{ callback: () => void }>;
  flushing: boolean;
  stackingAnimations: Set<AnimationRegistration>;
  aggregatedStackingCallback(
    progress: number,
    tween: AnimationFrame["tween"]
  ): void;
}

function isMoving(sheet: Controller) {
  return sheet.phase !== "open" || sheet.isStepping;
}

/** Maintains visual order and sequences openings within each sheet stack. */
export default class SheetStackRegistry extends Service {
  @service declare sheetLayerStore: SheetLayerStoreService;

  stacks = trackedMap<string | null, Stack>();

  /** Reusing a stack ID preserves its mounted sheets and outlet animations. */
  registerStack(stack: { id?: string }): string {
    const id = stack.id || guidFor(stack);
    const existing = untrack(() => this.stacks.get(id));
    if (existing) {
      existing.owner = stack;
      return id;
    }

    this.stacks.set(id, {
      id,
      owner: stack,
      sheets: trackedArray<Controller>(),
      mounted: trackedSet<Controller>(),
      pendingOpens: new Set(),
      flushing: false,
      stackingAnimations: new Set(),
      aggregatedStackingCallback(progress, tween) {
        for (const animation of this.stackingAnimations) {
          animation.callback(progress, tween);
        }
      },
    });
    return id;
  }

  /** A replaced root can be destroyed after its successor registers. */
  unregisterStack(stackId: string, owner?: object): void {
    const stack = this.stacks.get(stackId);
    if (!stack || (owner && stack.owner !== owner)) {
      return;
    }

    stack.pendingOpens.clear();
    for (const sheet of stack.mounted) {
      sheet.stackId = null;
    }
    this.#restoreOutletStyles(stack);
    this.stacks.delete(stackId);
  }

  /** Register a stack outlet until its modifier releases it. */
  registerStackingAnimation(
    stackId: string,
    animation: AnimationRegistration
  ): () => void {
    const stack = this.stacks.get(stackId);

    if (!stack) {
      return () => {};
    }

    return registerOutletAnimation(stack.stackingAnimations, animation);
  }

  /** Includes closed views that still own outlet styles. */
  hasMountedSheets(stackId: string): boolean {
    return Boolean(this.stacks.get(stackId)?.mounted.size);
  }

  registerSheetWithStack(stackId: string, controller: Controller): void {
    const stack = this.stacks.get(stackId);
    if (!stack) {
      // eslint-disable-next-line no-console
      console.warn(
        `[SheetStackRegistry] Stack ${stackId} not found when registering sheet`
      );
      return;
    }

    this.#mountSheet(stack, controller);
  }

  unregisterSheetFromStack(controller: Controller): void {
    const stack = this.stacks.get(controller.stackId);
    controller.stackId = null;
    this.#releaseSheet(stack, controller);
  }

  /** Move an open sheet without changing the order used for Escape and focus. */
  reparentSheet(stackId: string, controller: Controller): boolean {
    const target = this.stacks.get(stackId);
    if (!target || controller.stackId === stackId) {
      return false;
    }

    const source = this.stacks.get(controller.stackId);
    const index = this.sheetLayerStore.getStackInsertionIndex(
      controller,
      target.sheets
    );
    this.#mountSheet(target, controller);
    target.sheets.splice(index, 0, controller);

    // Releasing the old stack can immediately run a queued open.
    this.#releaseSheet(source, controller);
    return true;
  }

  activate(controller: Controller): void {
    const stack = this.stacks.get(controller.stackId);
    if (stack && !stack.sheets.includes(controller)) {
      stack.sheets.push(controller);
    }
  }

  /** Retained views still own outlet styles, but no longer cover their parent. */
  deactivate(controller: Controller): void {
    const stack = this.stacks.get(controller.stackId);
    if (stack) {
      this.#removeSheet(stack, controller);
    }
  }

  /** Active sheets in back-to-front order. */
  sheetsFor(stackId: string): readonly Controller[] {
    return this.stacks.get(stackId)?.sheets ?? [];
  }

  getTopmostSheetInStack(stackId: string): Controller | null {
    return this.sheetsFor(stackId).at(-1) ?? null;
  }

  isAnimating(stackId: string): boolean {
    return this.sheetsFor(stackId).some(isMoving);
  }

  /** Return a cancellation handle only if the request had to wait. */
  whenReady(stackId: string | null, callback: () => void): (() => void) | null {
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

  /** Run queued requests in order until the top sheet starts moving. */
  flushPendingOpens(stackId: string | null): void {
    const stack = this.stacks.get(stackId);
    if (!stack || stack.flushing || !stack.pendingOpens.size) {
      return;
    }

    // A callback can queue another open before mounting its own sheet.
    stack.flushing = true;
    try {
      for (const request of stack.pendingOpens) {
        const top = stack.sheets.at(-1);
        if (top && isMoving(top)) {
          break;
        }
        stack.pendingOpens.delete(request);
        request.callback();
      }
    } finally {
      stack.flushing = false;
    }
  }

  #mountSheet(stack: Stack, controller: Controller) {
    stack.mounted.add(controller);
    controller.stackId = stack.id;
  }

  #releaseSheet(stack: Stack | undefined, controller: Controller) {
    if (!stack?.mounted.delete(controller)) {
      return;
    }

    if (!stack.mounted.size) {
      this.#restoreOutletStyles(stack);
    }
    this.#removeSheet(stack, controller);
  }

  #removeSheet(stack: Stack, controller: Controller) {
    const index = stack.sheets.indexOf(controller);
    if (index !== -1) {
      stack.sheets.splice(index, 1);
      this.flushPendingOpens(stack.id);
    }
  }

  #restoreOutletStyles(stack: Stack) {
    for (const animation of stack.stackingAnimations) {
      animation.restorePersistedStyles?.();
    }
  }
}
