import { trackedMap } from "@ember/reactive/collections";
import { cancel, run, schedule } from "@ember/runloop";
import Service from "@ember/service";
import type Controller from "discourse/float-kit/components/d-sheet/controller";
import { tryFocus } from "discourse/float-kit/components/d-sheet/focus-containment";
import setupModalBoundary, {
  detectLayers,
} from "discourse/float-kit/components/d-sheet/modal-boundary";
import type Root from "discourse/float-kit/components/d-sheet/root";
import { EVENT_HANDLER_DEFAULTS } from "discourse/float-kit/components/d-sheet/sheet-configuration";
import {
  type Behavior,
  type BehaviorHandler,
  processBehavior,
} from "discourse/float-kit/lib/behavior-handler";

function containsElement({ view, rootElement }: Controller, element: Element) {
  return view?.contains(element) || rootElement?.contains(element);
}

function isOutsideClick(
  { view, rootElement, scrollContainer, backdrop }: Controller,
  target: Node
) {
  const insideView = view?.contains(target);
  if (!insideView && rootElement?.contains(target)) {
    return false;
  }

  return (
    target === scrollContainer ||
    target === backdrop ||
    (Boolean(view) && !insideView)
  );
}

interface FocusState {
  previousElement?: Element | null;
  focusWasInside?: boolean;
}

/** Coordinates focus and dismissal across sheets and related floating layers. */
export default class SheetLayerStore extends Service {
  #pendingInertUpdate?: {
    task: ReturnType<typeof schedule>;
    focusTarget?: Controller;
  };
  #layerFocusState = new Map<string, FocusState>();
  #registeredLayers = new Set<Element>();
  #boundary?: ReturnType<typeof setupModalBoundary>;
  #controllers = new Map<string, Controller>();
  #rootsByComponentId = trackedMap<string, Root>();
  #pointerDownOnBody = false;
  #globalListeners: AbortController | null = null;

  willDestroy(): void {
    super.willDestroy();
    this.cleanupInert();
    this.#cleanupGlobalListeners();
  }

  /** Add a sheet in presentation order. */
  registerSheet(controller: Controller): void {
    this.#controllers.set(controller.id, controller);
    this.#syncGlobalListeners();
  }

  /** A replaced controller no longer owns its registration. */
  hasSheet(controller: Controller): boolean {
    return this.#controllers.get(controller.id) === controller;
  }

  /** Reparenting must preserve the layer order used for focus and Escape. */
  getStackInsertionIndex(
    controller: Pick<Controller, "id">,
    siblings: readonly Pick<Controller, "id">[]
  ): number {
    let index = 0;
    for (const layer of this.#controllers.values()) {
      if (layer === controller) {
        return index;
      }
      if (layer === siblings[index]) {
        index++;
      }
    }
    return siblings.length;
  }

  /** Find the topmost other sheet containing a nested root or view. */
  findContainingSheet(
    element: Element | null,
    excludedController?: Controller
  ): Controller | null {
    if (!element) {
      return null;
    }

    return (
      this.#sheetsTopFirst().find(
        (sheet) =>
          sheet !== excludedController && containsElement(sheet, element)
      ) ?? null
    );
  }

  /** Release the sheet and detach document listeners after the last dismissal. */
  unregisterSheet(controller: Controller): void {
    if (!this.hasSheet(controller)) {
      return;
    }

    this.#controllers.delete(controller.id);
    this.#syncGlobalListeners();
  }

  /** Make a root available to external triggers. */
  registerRoot(componentId: string, rootComponent: Root): void {
    this.#rootsByComponentId.set(componentId, rootComponent);
  }

  /** Remove a root without disturbing a replacement using the same ID. */
  unregisterRoot(componentId: string, rootComponent: Root): void {
    if (this.#rootsByComponentId.get(componentId) === rootComponent) {
      this.#rootsByComponentId.delete(componentId);
    }
  }

  /** Look up a root by its public component ID. */
  getRootByComponentId(componentId: string): Root | undefined {
    return this.#rootsByComponentId.get(componentId);
  }

  /** Allow a portaled layer to receive focus while the sheet is modal. */
  registerAutomaticLayerElement(element: Element): void {
    if (!this.#registeredLayers.has(element)) {
      this.#registeredLayers.add(element);
      this.recalculateInertOutside({ recoverFocus: true });
    }
  }

  /** Remove a portaled layer from the allowed focus area. */
  unregisterAutomaticLayerElement(element: Element): void {
    if (this.#registeredLayers.delete(element)) {
      this.recalculateInertOutside({ recoverFocus: true });
    }
  }

  /** Reconcile modal boundaries after rendering, optionally bringing focus back inside. */
  recalculateInertOutside({ recoverFocus = false } = {}): void {
    this.#pendingInertUpdate ??= {
      task: schedule("afterRender", this, this.flushInertOutside),
    };
    if (recoverFocus) {
      this.#pendingInertUpdate.focusTarget = this.#sheetsTopFirst()[0];
    }
  }

  /** Apply pending focus restrictions immediately. */
  flushInertOutside(): void {
    const focusTarget = this.#pendingInertUpdate?.focusTarget;
    this.#cancelInertUpdate();

    const sheets = this.#sheetsTopFirst();
    const { rootElements, viewElement } = this.#collectSheetViews(sheets);

    if (!viewElement) {
      this.cleanupInert();
      return;
    }

    const previous = this.#boundary;
    // A flush can precede delivery of the observer's pending mutations.
    const detectedLayers = detectLayers(viewElement);
    for (const element of [...this.#registeredLayers, ...detectedLayers]) {
      if (element.isConnected) {
        rootElements.add(element);
      }
    }

    const roots = [...rootElements];
    if (previous?.viewElement !== viewElement || !previous.matches(roots)) {
      previous?.cleanup();
      this.#boundary = setupModalBoundary({
        rootElements: roots,
        viewElement,
        detectedLayers,
        recoverFocus: () =>
          this.recalculateInertOutside({ recoverFocus: true }),
        lastFocused: previous?.lastFocused,
      });
    }

    const active = document.activeElement;
    if (
      focusTarget?.canAcceptDismissRequest &&
      focusTarget === sheets[0] &&
      active &&
      !roots.some((root) => root.contains(active))
    ) {
      focusTarget.executeAutoFocusOnPresent();
    }
  }

  /** Restore the elements made inert by this store. */
  cleanupInert(): void {
    this.#cancelInertUpdate();
    this.#boundary?.cleanup();
    this.#boundary = undefined;
  }

  /** Offer Escape to the front sheet before any layers below it. */
  consumeEscapeKey(event: KeyboardEvent): void {
    this.#dispatchDismissal((sheet) => {
      const behavior = processBehavior({
        handler: sheet.onEscapeKeyDown,
        defaultBehavior: EVENT_HANDLER_DEFAULTS.onEscapeKeyDown,
        nativeEvent: event,
      });

      if (behavior.nativePreventDefault) {
        event.preventDefault();
      }
      return behavior;
    });
  }

  /** Dispatch an outside click until a sheet consumes it. */
  consumeClickOutside(event: MouseEvent): void {
    const { target } = event;
    const startedOnBody = this.#pointerDownOnBody;
    this.#pointerDownOnBody = false;

    if (!(target instanceof Node) || !target.isConnected) {
      return;
    }

    const element = target instanceof Element ? target : target.parentElement;
    if (
      (target === document.body && !startedOnBody) ||
      element?.matches('[data-d-sheet~="pass-through"] *') ||
      [...this.#registeredLayers].some((layer) => layer.contains(target)) ||
      this.#boundary?.detectedLayers.some((layer) => layer.contains(target))
    ) {
      return;
    }

    this.#dispatchDismissal((sheet) => {
      if (!isOutsideClick(sheet, target)) {
        return;
      }

      return processBehavior({
        handler: sheet.onClickOutside,
        defaultBehavior: EVENT_HANDLER_DEFAULTS.onClickOutside,
        nativeEvent: event,
      });
    });
  }

  /** Remember the trigger that should regain focus on dismissal. */
  setLayerFocusedLastBeforeShowing(
    sheetId: string,
    element: Element | null
  ): void {
    this.#focusStateFor(sheetId).previousElement = element;
  }

  /** Use the active element when no trigger was recorded. */
  captureLayerFocusedLastBeforeShowingFromActive(sheetId: string): void {
    this.#focusStateFor(sheetId).previousElement ??= document.activeElement;
  }

  /** Remember whether dismissal started with focus inside the sheet. */
  captureLayerFocusWasInsideOnClose(
    sheetId: string,
    viewElement: Element | null
  ): void {
    this.#focusStateFor(sheetId).focusWasInside = viewElement?.contains(
      document.activeElement
    );
  }

  /** Restore focus unless it has already moved outside the closing sheet. */
  executeLayerDismissAutoFocus({
    sheetId,
    viewElement,
    onDismissAutoFocus,
  }: {
    sheetId: string;
    viewElement: Element | null;
    onDismissAutoFocus?: BehaviorHandler<"focus", null>;
  }): void {
    const state = this.#layerFocusState.get(sheetId);
    this.clearLayerFocusState(sheetId);

    if (!state?.focusWasInside) {
      return;
    }

    const active = document.activeElement;
    if (active && active !== document.body && !viewElement?.contains(active)) {
      return;
    }

    const behavior = processBehavior({
      nativeEvent: null,
      defaultBehavior: EVENT_HANDLER_DEFAULTS.onDismissAutoFocus,
      handler: onDismissAutoFocus,
    });

    if (behavior.focus) {
      const { previousElement } = state;
      tryFocus(previousElement?.isConnected ? previousElement : document.body);
    }
  }

  /** Discard focus history for a released sheet. */
  clearLayerFocusState(sheetId: string): void {
    this.#layerFocusState.delete(sheetId);
  }

  #focusStateFor(sheetId: string): FocusState {
    let state = this.#layerFocusState.get(sheetId);
    if (!state) {
      state = {};
      this.#layerFocusState.set(sheetId, state);
    }
    return state;
  }

  #sheetsTopFirst() {
    return [...this.#controllers.values()].reverse();
  }

  #dispatchDismissal(
    resolve: (
      sheet: Controller
    ) => Behavior<"dismiss" | "stopOverlayPropagation"> | undefined
  ) {
    for (const sheet of this.#sheetsTopFirst()) {
      if (!sheet.canAcceptDismissRequest) {
        return;
      }

      const behavior = resolve(sheet);
      if (!behavior) {
        return;
      }
      if (behavior.dismiss && sheet.role !== "alertdialog") {
        sheet.requestDismiss();
      }
      if (behavior.stopOverlayPropagation) {
        return;
      }
    }
  }

  #cancelInertUpdate() {
    cancel(this.#pendingInertUpdate?.task);
    this.#pendingInertUpdate = undefined;
  }

  #collectSheetViews(sheets: readonly Controller[]) {
    const rootElements = new Set<Element>();
    let viewElement = null;

    for (const sheet of sheets) {
      if (sheet.view) {
        rootElements.add(sheet.view);
      }

      if (sheet.inertOutside) {
        viewElement = sheet.view;
        break;
      }
    }

    return { rootElements, viewElement };
  }

  #syncGlobalListeners() {
    if (!this.#controllers.size) {
      this.#cleanupGlobalListeners();
      return;
    }

    if (this.#globalListeners) {
      return;
    }

    const handlePointerDown = (event: PointerEvent) => {
      this.#pointerDownOnBody = event.target === document.body;
    };

    const handleClick = (event: MouseEvent) => {
      run(() => this.consumeClickOutside(event));
    };

    const handleKeyDown = (event: KeyboardEvent) => {
      if (event.key === "Escape") {
        run(() => this.consumeEscapeKey(event));
      }
    };

    this.#globalListeners = new AbortController();
    const { signal } = this.#globalListeners;
    document.addEventListener("pointerdown", handlePointerDown, {
      capture: true,
      signal,
    });
    document.addEventListener("click", handleClick, { capture: true, signal });
    document.addEventListener("keydown", handleKeyDown, { signal });
  }

  #cleanupGlobalListeners() {
    this.#globalListeners?.abort();
    this.#globalListeners = null;
    this.#pointerDownOnBody = false;
  }
}
