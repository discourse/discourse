import { cancel, run, schedule } from "@ember/runloop";
import Service from "@ember/service";
import Controller from "discourse/float-kit/components/d-sheet/controller";
import setupFocusContainment, {
  tryFocus,
} from "discourse/float-kit/components/d-sheet/focus-containment";
import type Root from "discourse/float-kit/components/d-sheet/root";
import {
  type Behavior,
  type BehaviorHandler,
  processBehavior,
} from "discourse/float-kit/lib/behavior-handler";
import acquireInert from "discourse/float-kit/lib/inert";
import { isCloneElement } from "discourse/float-kit/lib/utils";

// TODO(typescript-pending): Use Controller once the registered elements are typed beyond null.
interface LayerElements {
  view: HTMLElement | null;
  rootElement: HTMLElement | null;
  backdrop: HTMLElement | null;
  scrollContainer: HTMLElement | null;
}

function sameLayerOrder(
  previous: readonly Element[],
  next: readonly Element[]
) {
  return (
    previous.length === next.length &&
    previous.every((element, index) => element === next[index])
  );
}

function containsElement(
  { view, rootElement }: LayerElements,
  element: Element
) {
  return view?.contains(element) || rootElement?.contains(element);
}

function isOutsideClick(
  { view, rootElement, scrollContainer, backdrop }: LayerElements,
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

const LIVE_REGION = '[aria-live], [data-live-announcer="true"]';

/** Coordinates focus and dismissal across sheets and related floating layers. */
export default class SheetLayerStore extends Service {
  #pendingInertUpdate?: {
    task: ReturnType<typeof schedule>;
    focusTarget?: Controller;
  };
  #layerFocusState = new Map<string, FocusState>();
  #inertElements = new Map<HTMLElement, () => void>();
  #registeredLayers = new Set<Element>();
  #detectedLayers: Element[] = [];
  #mutationObserver: MutationObserver | null = null;
  #automaticLayerDetectionObserver: MutationObserver | null = null;
  #automaticLayerDetectionView: Element | null = null;
  #focusContainmentCleanup: (() => void) | null = null;
  #focusContainmentLastElement: Element | null = null;
  #controllers = new Map<string, Controller>();
  #rootsByComponentId = new Map<string, Root>();
  #pointerDownOnBody = false;
  #protectedRoots: Element[] = [];
  #globalListeners: AbortController | null = null;

  willDestroy(): void {
    super.willDestroy();
    this.#cancelInertUpdate();
    this.cleanupInert();
    this.#cleanupGlobalListeners();
    this.#focusContainmentLastElement = null;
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
    this.#runInertOutsideRecalculation(focusTarget);
  }

  /** Restore the elements made inert by this store. */
  cleanupInert(): void {
    this.#focusContainmentCleanup?.();
    this.#focusContainmentCleanup = null;

    this.#mutationObserver?.disconnect();
    this.#mutationObserver = null;

    for (const release of this.#inertElements.values()) {
      release();
    }
    this.#inertElements.clear();

    this.#protectedRoots = [];
  }

  /** Offer Escape to the front sheet before any layers below it. */
  consumeEscapeKey(event: KeyboardEvent): void {
    this.#dispatchDismissal((sheet) => {
      const behavior = processBehavior({
        handler: sheet.onEscapeKeyDown,
        defaultBehavior: Controller.EVENT_HANDLER_DEFAULTS.onEscapeKeyDown,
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
      this.#automaticLayerElements().some((layer) => layer.contains(target))
    ) {
      return;
    }

    this.#dispatchDismissal((sheet) => {
      if (!isOutsideClick(sheet, target)) {
        return;
      }

      return processBehavior({
        handler: sheet.onClickOutside,
        defaultBehavior: Controller.EVENT_HANDLER_DEFAULTS.onClickOutside,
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
      defaultBehavior: Controller.EVENT_HANDLER_DEFAULTS.onDismissAutoFocus,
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

  #runInertOutsideRecalculation(focusTarget?: Controller) {
    const sheets = this.#sheetsTopFirst();
    const { rootElements, viewElement } = this.#collectSheetViews(sheets);

    if (!viewElement) {
      this.cleanupInert();
      this.#cleanupAutomaticLayerDetection();
      this.#focusContainmentLastElement = null;
      return;
    }

    const viewChanged = this.#automaticLayerDetectionView !== viewElement;
    if (viewChanged) {
      this.#cleanupAutomaticLayerDetection();
      this.#setupAutomaticLayerDetection(viewElement);
    }

    for (const element of this.#automaticLayerElements()) {
      if (element.isConnected) {
        rootElements.add(element);
      }
    }

    const roots = [...rootElements];
    if (viewChanged || !sameLayerOrder(this.#protectedRoots, roots)) {
      this.cleanupInert();
      const guardElements = this.#setupFocusContainment(roots, viewElement);
      this.#observeInertOutside([...roots, ...guardElements]);
      this.#protectedRoots = roots;
    }

    if (focusTarget && focusTarget === sheets[0]) {
      this.#moveFocusIfNecessary(rootElements, focusTarget);
    }
  }

  #collectSheetViews(
    sheets: readonly (Pick<Controller, "inertOutside"> & LayerElements)[]
  ) {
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

  #setupFocusContainment(
    rootElements: readonly Element[],
    viewElement: Element
  ) {
    const { cleanup, guardElements } = setupFocusContainment({
      rootElements,
      viewElement,
      getElementFocusedLast: () => this.#focusContainmentLastElement,
      setElementFocusedLast: (element) => {
        this.#focusContainmentLastElement = element;
      },
    });

    this.#focusContainmentCleanup = cleanup;
    return guardElements;
  }

  #moveFocusIfNecessary(rootElements: Set<Element>, topmostSheet: Controller) {
    const activeElement = document.activeElement;
    if (!activeElement || !topmostSheet.canAcceptDismissRequest) {
      return;
    }

    for (const root of rootElements) {
      if (root.contains(activeElement)) {
        return;
      }
    }

    topmostSheet.executeAutoFocusOnPresent();
  }

  #observeInertOutside(roots: readonly Element[]) {
    let branches = this.#syncInert(roots);

    const affectsBoundary = ({
      type,
      target,
      addedNodes,
      removedNodes,
    }: MutationRecord) => {
      if (roots.some((root) => root.contains(target))) {
        return false;
      }

      if (type === "attributes") {
        return true;
      }

      if (target instanceof Element && branches.has(target)) {
        return [...addedNodes, ...removedNodes].some(
          (node) => node instanceof Element
        );
      }

      // A new announcement can expose a path through an otherwise inert subtree.
      return [...addedNodes].some(
        (node) =>
          node instanceof Element &&
          (node.matches(LIVE_REGION) || node.querySelector(LIVE_REGION))
      );
    };

    const removesRoot = ({ removedNodes }: MutationRecord) =>
      [...removedNodes].some(
        (node) => node instanceof Element && roots.includes(node)
      );

    this.#mutationObserver = new MutationObserver((mutations) => {
      if (!mutations.some(affectsBoundary)) {
        return;
      }

      // Reinserting a layer can leave its guards behind without changing layer order.
      if (mutations.some(removesRoot)) {
        this.#protectedRoots = [];
        this.recalculateInertOutside({ recoverFocus: true });
      } else {
        branches = this.#syncInert(roots);
      }
    });
    this.#mutationObserver.observe(document, {
      childList: true,
      subtree: true,
      attributeFilter: ["aria-live", "data-live-announcer"],
    });
  }

  #syncInert(roots: readonly Element[]) {
    const protectedRoots = [
      ...roots,
      ...document.querySelectorAll(LIVE_REGION),
    ];
    const branches = new Set<Element>();
    const outside = new Set<HTMLElement>();

    const visit = (element: Element) => {
      if (protectedRoots.includes(element) || element.matches("head, script")) {
        return;
      }

      if (
        element instanceof HTMLElement &&
        element.getAttribute("role") !== "row" &&
        !protectedRoots.some((root) => element.contains(root))
      ) {
        outside.add(element);
        return;
      }

      branches.add(element);
      for (const child of element.children) {
        visit(child);
      }
    };
    visit(document.documentElement);

    for (const [element, release] of this.#inertElements) {
      if (!outside.delete(element)) {
        release();
        this.#inertElements.delete(element);
      }
    }
    for (const element of outside) {
      const release = acquireInert(element);
      if (release) {
        this.#inertElements.set(element, release);
      }
    }
    return branches;
  }

  #automaticLayerElements() {
    return [...this.#registeredLayers, ...this.#detectedLayers];
  }

  #setupAutomaticLayerDetection(viewElement: Element) {
    this.#automaticLayerDetectionView = viewElement;
    this.#scanAutomaticLayerElements(viewElement);

    this.#automaticLayerDetectionObserver = new MutationObserver(() => {
      if (this.#scanAutomaticLayerElements(viewElement)) {
        this.recalculateInertOutside({ recoverFocus: true });
      }
    });

    this.#automaticLayerDetectionObserver.observe(document.documentElement, {
      childList: true,
    });
    this.#automaticLayerDetectionObserver.observe(document.body, {
      childList: true,
    });
  }

  #cleanupAutomaticLayerDetection() {
    this.#automaticLayerDetectionObserver?.disconnect();
    this.#automaticLayerDetectionObserver = null;
    this.#automaticLayerDetectionView = null;
    this.#detectedLayers = [];
  }

  #scanAutomaticLayerElements(viewElement: Element) {
    const detectedElements: Element[] = [];
    const host = viewElement.closest("body > *");
    let candidate = host
      ? host.nextElementSibling
      : document.body.firstElementChild;

    while (candidate) {
      if (
        !candidate.matches("script, [data-d-sheet]") &&
        !isCloneElement(candidate)
      ) {
        detectedElements.push(candidate);
      }
      candidate = candidate.nextElementSibling;
    }

    if (sameLayerOrder(this.#detectedLayers, detectedElements)) {
      return false;
    }

    this.#detectedLayers = detectedElements;
    return true;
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
    this.#cleanupAutomaticLayerDetection();
    this.#globalListeners?.abort();
    this.#globalListeners = null;
    this.#pointerDownOnBody = false;
  }
}
