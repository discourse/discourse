import { action } from "@ember/object";
import { cancel, run, schedule } from "@ember/runloop";
import Service from "@ember/service";
import type Controller from "discourse/float-kit/components/d-sheet/controller";
import setupFocusContainment from "discourse/float-kit/components/d-sheet/focus-containment";
import type Root from "discourse/float-kit/components/d-sheet/root";
import { processBehavior } from "discourse/float-kit/lib/behavior-handler";
import { isCloneElement } from "discourse/float-kit/lib/utils";

// TODO(typescript-pending): Use Controller once the registered elements are typed beyond null.
interface LayerElements {
  view: HTMLElement | null;
  rootElement: HTMLElement | null;
  backdrop: HTMLElement | null;
  scrollContainer: HTMLElement | null;
}

interface FocusState {
  previousElement?: Element | null;
  focusWasInside?: boolean;
}

const inertRefCounts = new WeakMap<Element, number>();

/** Coordinates focus and dismissal across sheets and related floating layers. */
export default class SheetLayerStore extends Service {
  /** Mounted roots addressable by a trigger outside the sheet. */
  rootsByComponentId = new Map<string, Root>();

  /** Pending work that a newly mounted sheet can flush before moving focus. */
  recalculateInertTimeout: ReturnType<typeof schedule> | null = null;
  #layerFocusState = new Map<string, FocusState>();
  #inertElements = new Set<HTMLElement>();
  #manualAutomaticLayerElements = new Set<Element>();
  #detectedAutomaticLayerElements = new Set<Element>();
  #mutationObserver: MutationObserver | null = null;
  #automaticLayerDetectionObserver: MutationObserver | null = null;
  #automaticLayerDetectionView: Element | null = null;
  #recoverFocusOnNextRecalculation = false;
  #focusContainmentCleanup: (() => void) | null = null;
  #focusContainmentLastElement: Element | null = null;
  #controllers = new Map<string, Controller>();
  #pointerDownTarget: EventTarget | null = null;
  #protectedRootElements = new Set<Element>();
  #globalListeners: AbortController | null = null;

  willDestroy(): void {
    super.willDestroy();
    cancel(this.recalculateInertTimeout!);
    this.recalculateInertTimeout = null;
    this.#recoverFocusOnNextRecalculation = false;
    this.cleanupInert();
    this.#cleanupGlobalListeners();
    this.#focusContainmentLastElement = null;
  }

  /** Add a sheet in presentation order. */
  registerSheet(controller: Controller): void {
    if (!controller?.id) {
      return;
    }

    this.#controllers.set(controller.id, controller);
    this.#syncGlobalListeners();
  }

  /** A replaced controller no longer owns its registration. */
  hasSheet(controllerOrId: Controller | string): boolean {
    if (typeof controllerOrId === "string") {
      return this.#controllers.has(controllerOrId);
    }

    return (
      !!controllerOrId &&
      this.#controllers.get(controllerOrId.id) === controllerOrId
    );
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

    for (const controller of this.#sheetsTopFirst()) {
      if (controller === excludedController) {
        continue;
      }

      if (
        (controller as LayerElements).view?.contains(element) ||
        (controller as LayerElements).rootElement?.contains(element)
      ) {
        return controller;
      }
    }

    return null;
  }

  /** Release the sheet and detach document listeners after the last dismissal. */
  unregisterSheet(controllerOrId: Controller | string): void {
    if (!this.hasSheet(controllerOrId)) {
      return;
    }

    const id =
      typeof controllerOrId === "string" ? controllerOrId : controllerOrId.id;
    this.#controllers.delete(id);
    this.#syncGlobalListeners();
  }

  /** Make a root available to external triggers. */
  registerRoot(componentId: string, rootComponent: Root): void {
    if (!componentId) {
      return;
    }

    this.rootsByComponentId.set(componentId, rootComponent);
  }

  /** Remove a root without disturbing a replacement using the same ID. */
  unregisterRoot(componentId: string, rootComponent?: Root): void {
    if (!componentId) {
      return;
    }

    if (
      rootComponent &&
      this.rootsByComponentId.get(componentId) !== rootComponent
    ) {
      return;
    }

    this.rootsByComponentId.delete(componentId);
  }

  /** Look up a root by its public component ID. */
  getRootByComponentId(componentId: string): Root | undefined {
    return this.rootsByComponentId.get(componentId);
  }

  /** Allow a portaled layer to receive focus while the sheet is modal. */
  @action
  registerAutomaticLayerElement(element: Element): void {
    if (element && !this.#manualAutomaticLayerElements.has(element)) {
      this.#manualAutomaticLayerElements.add(element);
      this.recalculateInertOutside({ recoverFocus: true });
    }
  }

  /** Remove a portaled layer from the allowed focus area. */
  @action
  unregisterAutomaticLayerElement(element: Element): void {
    if (element && this.#manualAutomaticLayerElements.delete(element)) {
      this.recalculateInertOutside({ recoverFocus: true });
    }
  }

  /** Reconcile modal boundaries after rendering, optionally bringing focus back inside. */
  recalculateInertOutside({ recoverFocus = false } = {}): void {
    cancel(this.recalculateInertTimeout!);
    this.#recoverFocusOnNextRecalculation = recoverFocus;

    this.recalculateInertTimeout = schedule("afterRender", () => {
      this.recalculateInertTimeout = null;
      this.#recoverFocusOnNextRecalculation = false;
      this.#runInertOutsideRecalculation(recoverFocus);
    });
  }

  /** Apply pending focus restrictions immediately. */
  flushInertOutside(): void {
    const recoverFocus = this.#recoverFocusOnNextRecalculation;
    cancel(this.recalculateInertTimeout!);
    this.recalculateInertTimeout = null;
    this.#recoverFocusOnNextRecalculation = false;
    this.#runInertOutsideRecalculation(recoverFocus);
  }

  /** Restore the elements made inert by this store. */
  cleanupInert(): void {
    this.#focusContainmentCleanup?.();
    this.#focusContainmentCleanup = null;

    this.#mutationObserver?.disconnect();
    this.#mutationObserver = null;

    for (const element of this.#inertElements) {
      const count = inertRefCounts.get(element);
      if (count === 1) {
        element.inert = false;
        inertRefCounts.delete(element);
      } else if (count !== undefined) {
        inertRefCounts.set(element, count - 1);
      }
    }

    this.#inertElements.clear();
    this.#protectedRootElements.clear();
  }

  /** Offer Escape to the front sheet before any layers below it. */
  consumeEscapeKey(event: KeyboardEvent): void {
    for (const sheet of this.#sheetsTopFirst()) {
      if (!sheet.canAcceptDismissRequest) {
        return;
      }

      const behavior = processBehavior({
        handler: sheet.onEscapeKeyDown,
        defaultBehavior: {
          nativePreventDefault: true,
          dismiss: true,
          stopOverlayPropagation: true,
        },
        nativeEvent: event,
      });

      if (behavior.nativePreventDefault) {
        event.preventDefault();
      }

      if (behavior.dismiss && sheet.role !== "alertdialog") {
        sheet.requestDismiss();
      }

      if (behavior.stopOverlayPropagation) {
        return;
      }
    }
  }

  /** Dispatch an outside click until a sheet consumes it. */
  consumeClickOutside(event: MouseEvent): void {
    const target = event.target as Node | null;
    const targetElement =
      target instanceof Element ? target : target?.parentElement;

    if (
      targetElement?.matches('[data-d-sheet~="pass-through"] *') ||
      !target?.isConnected ||
      (target === document.body && this.#pointerDownTarget !== document.body) ||
      this.#targetIsInAutomaticLayer(target)
    ) {
      this.#pointerDownTarget = null;
      return;
    }

    for (const sheet of this.#sheetsTopFirst()) {
      if (!sheet.canAcceptDismissRequest) {
        break;
      }

      const { view, rootElement, scrollContainer, backdrop } =
        sheet as LayerElements;
      if (rootElement?.contains(target) && !view?.contains(target)) {
        break;
      }

      const isClickOutside =
        target === scrollContainer ||
        target === backdrop ||
        (view && !view.contains(target));
      if (!isClickOutside) {
        break;
      }

      const behavior = processBehavior({
        handler: sheet.onClickOutside,
        defaultBehavior: { dismiss: true, stopOverlayPropagation: true },
        nativeEvent: event,
      });

      if (behavior.dismiss && sheet.role !== "alertdialog") {
        sheet.requestDismiss();
      }

      if (behavior.stopOverlayPropagation) {
        break;
      }
    }

    this.#pointerDownTarget = null;
  }

  /** Remember the trigger that should regain focus on dismissal. */
  setLayerFocusedLastBeforeShowing(
    sheetId: string,
    element: Element | null
  ): void {
    if (sheetId) {
      this.#focusStateFor(sheetId).previousElement = element ?? null;
    }
  }

  /** Use the active element when no trigger was recorded. */
  captureLayerFocusedLastBeforeShowingFromActive(sheetId: string): void {
    if (sheetId) {
      this.#focusStateFor(sheetId).previousElement ??= document.activeElement;
    }
  }

  /** Remember whether dismissal started with focus inside the sheet. */
  captureLayerFocusWasInsideOnClose(
    sheetId: string,
    viewElement: Element | null
  ): void {
    if (sheetId) {
      this.#focusStateFor(sheetId).focusWasInside = viewElement?.contains(
        document.activeElement
      );
    }
  }

  /** Restore focus unless it has already moved outside the closing sheet. */
  executeLayerDismissAutoFocus({
    sheetId,
    viewElement,
    onDismissAutoFocus,
  }: {
    sheetId: string;
    viewElement: Element | null;
    onDismissAutoFocus?: Parameters<
      typeof processBehavior<"focus", null>
    >[0]["handler"];
  }): void {
    const state = this.#layerFocusState.get(sheetId);
    this.clearLayerFocusState(sheetId);

    const activeElement = document.activeElement;
    if (
      !state?.focusWasInside ||
      (!viewElement?.contains(activeElement) &&
        document.contains(activeElement))
    ) {
      return;
    }

    const behavior = processBehavior({
      nativeEvent: null,
      defaultBehavior: { focus: true },
      handler: onDismissAutoFocus,
    });

    if (behavior.focus) {
      const target = document.contains(state.previousElement!)
        ? state.previousElement
        : document.body;
      (target as HTMLElement).focus({ preventScroll: true });
    }
  }

  /** Discard focus history for a released sheet. */
  clearLayerFocusState(sheetId: string): void {
    this.#layerFocusState.delete(sheetId);
  }

  #focusStateFor(sheetId: string): FocusState {
    if (!this.#layerFocusState.has(sheetId)) {
      this.#layerFocusState.set(sheetId, {});
    }
    return this.#layerFocusState.get(sheetId)!;
  }

  #sheetsTopFirst() {
    return [...this.#controllers.values()].reverse();
  }

  #runInertOutsideRecalculation(recoverFocus = false) {
    const sheets = this.#sheetsTopFirst();
    let { rootElements, viewElement } =
      this.#collectFocusContainmentState(sheets);

    if (!viewElement) {
      this.cleanupInert();
      this.#cleanupAutomaticLayerDetection();
      this.#focusContainmentLastElement = null;
      return;
    }

    let protectedRootElements =
      this.#collectProtectedRootElements(rootElements);
    const rootsChanged =
      this.#automaticLayerDetectionView !== viewElement ||
      !this.#setsAreEqual(this.#protectedRootElements, protectedRootElements);

    if (rootsChanged) {
      this.cleanupInert();
      this.#cleanupAutomaticLayerDetection();
      this.#setupAutomaticLayerDetection(viewElement);

      ({ rootElements, viewElement } =
        this.#collectFocusContainmentState(sheets));
      protectedRootElements = this.#collectProtectedRootElements(rootElements);

      const guardElements = this.#setupFocusContainment(
        rootElements,
        viewElement
      );
      const inertRootElements = new Set([
        ...protectedRootElements,
        ...guardElements,
      ]);

      this.#applyInert(inertRootElements);
      this.#protectedRootElements = protectedRootElements;
    }

    if (recoverFocus) {
      this.#moveFocusIfNecessary(rootElements, sheets[0]);
    }
  }

  #collectFocusContainmentState(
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

    for (const element of this.#automaticLayerElements()) {
      if (element.isConnected) {
        rootElements.add(element);
      }
    }

    return { rootElements, viewElement };
  }

  #collectProtectedRootElements(rootElements: Set<Element>) {
    return new Set([
      ...rootElements,
      ...document.querySelectorAll("[aria-live]"),
    ]);
  }

  #setupFocusContainment(
    rootElements: Set<Element>,
    viewElement: Element | null
  ) {
    const { cleanup, guardElements } = setupFocusContainment({
      rootElements: [...rootElements],
      viewElement,
      getElementFocusedLast: () => this.#focusContainmentLastElement,
      setElementFocusedLast: (element) => {
        this.#focusContainmentLastElement = element;
      },
    });

    this.#focusContainmentCleanup = cleanup;
    return guardElements;
  }

  #targetIsInAutomaticLayer(target: Node | null) {
    if (!(target instanceof Node)) {
      return false;
    }

    for (const element of this.#automaticLayerElements()) {
      if (element.isConnected && element.contains(target)) {
        return true;
      }
    }

    return false;
  }

  #moveFocusIfNecessary(rootElements: Set<Element>, topmostSheet?: Controller) {
    const activeElement = document.activeElement;
    if (!activeElement) {
      return;
    }

    const focusInRoot = [...rootElements].some((root) =>
      root.contains(activeElement)
    );

    if (focusInRoot) {
      return;
    }

    if (topmostSheet?.canAcceptDismissRequest) {
      topmostSheet.executeAutoFocusOnPresent?.();
    }
  }

  #applyInert(rootElements: Set<Element>) {
    const rootElementsArray = [...rootElements];

    const treeWalker = document.createTreeWalker(
      document,
      NodeFilter.SHOW_ELEMENT,
      {
        acceptNode: (node: Element) => {
          if (
            node instanceof HTMLElement &&
            node.dataset.liveAnnouncer === "true"
          ) {
            rootElements.add(node);
          }

          if (
            node.tagName === "HEAD" ||
            node.tagName === "SCRIPT" ||
            rootElements.has(node) ||
            (node.parentElement && this.#inertElements.has(node.parentElement))
          ) {
            return NodeFilter.FILTER_REJECT;
          }

          if (
            (node instanceof HTMLElement &&
              node.getAttribute("role") === "row") ||
            rootElementsArray.some((root) => node.contains(root))
          ) {
            return NodeFilter.FILTER_SKIP;
          }

          return NodeFilter.FILTER_ACCEPT;
        },
      }
    );

    let node = treeWalker.nextNode();
    while (node) {
      this.#makeElementInert(node as HTMLElement);
      node = treeWalker.nextNode();
    }

    this.#setupMutationObserver(rootElements);
  }

  #makeElementInert(element: HTMLElement) {
    if (this.#inertElements.has(element)) {
      return;
    }

    const count = inertRefCounts.get(element) ?? 0;
    if (count === 0) {
      if (element.hasAttribute("inert")) {
        return;
      }
      element.inert = true;
    }
    this.#inertElements.add(element);
    inertRefCounts.set(element, count + 1);
  }

  #setupMutationObserver(rootElements: Set<Element>) {
    this.#mutationObserver = new MutationObserver((mutations) => {
      for (const mutation of mutations) {
        if (mutation.type !== "childList" || mutation.addedNodes.length === 0) {
          continue;
        }

        const allProtected = [...rootElements, ...this.#inertElements];
        if (allProtected.some((el) => el.contains(mutation.target))) {
          continue;
        }

        for (const addedNode of mutation.addedNodes) {
          if (!(addedNode instanceof HTMLElement)) {
            continue;
          }

          if (addedNode.dataset.liveAnnouncer === "true") {
            rootElements.add(addedNode);
          } else {
            this.#makeElementInert(addedNode);
          }
        }
      }
    });

    this.#mutationObserver.observe(document, {
      childList: true,
      subtree: true,
    });
  }

  #automaticLayerElements() {
    return new Set([
      ...this.#manualAutomaticLayerElements,
      ...this.#detectedAutomaticLayerElements,
    ]);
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
    this.#detectedAutomaticLayerElements.clear();
  }

  #scanAutomaticLayerElements(viewElement: Element) {
    const detectedElements = new Set<Element>();
    const topLevelElement = this.#bodyChildForElement(viewElement);
    let candidate = topLevelElement
      ? topLevelElement.nextElementSibling
      : document.body.firstElementChild;

    while (candidate) {
      if (!this.#isIgnoredAutomaticLayerElement(candidate)) {
        detectedElements.add(candidate);
      }
      candidate = candidate.nextElementSibling;
    }

    const changed = !this.#setsAreEqual(
      detectedElements,
      this.#detectedAutomaticLayerElements
    );

    this.#detectedAutomaticLayerElements = detectedElements;
    return changed;
  }

  #bodyChildForElement(element: Element) {
    for (
      let parent: Element | null = element;
      parent;
      parent = parent.parentElement
    ) {
      if (parent.parentElement === document.body) {
        return parent;
      }
    }

    return null;
  }

  #isIgnoredAutomaticLayerElement(element: Element) {
    return (
      element.tagName === "SCRIPT" ||
      element.matches("[data-d-sheet]") ||
      isCloneElement(element)
    );
  }

  #setsAreEqual(first: Set<Element>, second: Set<Element>) {
    if (first.size !== second.size) {
      return false;
    }

    for (const value of first) {
      if (!second.has(value)) {
        return false;
      }
    }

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
      run(() => {
        this.#pointerDownTarget = event.target;
      });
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
    this.#pointerDownTarget = null;
  }
}
