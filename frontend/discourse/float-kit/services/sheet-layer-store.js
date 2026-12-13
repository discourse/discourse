import { action } from "@ember/object";
import { cancel, run, schedule } from "@ember/runloop";
import Service from "@ember/service";
import setupFocusContainment from "discourse/float-kit/components/d-sheet/focus-containment";
import { processBehavior } from "discourse/float-kit/lib/behavior-handler";
import { isCloneElement } from "discourse/float-kit/lib/utils";

const inertRefCounts = new WeakMap();

export default class SheetLayerStore extends Service {
  rootsByComponentId = new Map();
  recalculateInertTimeout = null;
  #layerFocusState = new Map();
  #inertElements = new Set();
  #manualAutomaticLayerElements = new Set();
  #detectedAutomaticLayerElements = new Set();
  #mutationObserver = null;
  #automaticLayerDetectionObserver = null;
  #automaticLayerDetectionView = null;
  #recoverFocusOnNextRecalculation = false;
  #focusContainmentCleanup = null;
  #focusContainmentLastElement = null;
  #controllers = new Map();
  #pointerDownTarget = null;
  #protectedRootElements = new Set();
  #globalListeners = null;

  willDestroy() {
    super.willDestroy();
    cancel(this.recalculateInertTimeout);
    this.recalculateInertTimeout = null;
    this.#recoverFocusOnNextRecalculation = false;
    this.cleanupInert();
    this.#cleanupGlobalListeners();
    this.#focusContainmentLastElement = null;
  }

  registerSheet(controller) {
    if (!controller?.id) {
      return;
    }

    this.#controllers.set(controller.id, controller);
    this.#syncGlobalListeners();
  }

  hasSheet(controllerOrId) {
    if (typeof controllerOrId === "string") {
      return this.#controllers.has(controllerOrId);
    }

    return (
      !!controllerOrId &&
      this.#controllers.get(controllerOrId.id) === controllerOrId
    );
  }

  /** Reparenting must preserve the layer order used for focus and Escape. */
  getStackInsertionIndex(controller, siblings) {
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

  findContainingSheet(element, excludedController) {
    if (!element) {
      return null;
    }

    for (const controller of this.#sheetsTopFirst()) {
      if (controller === excludedController) {
        continue;
      }

      if (
        controller.view?.contains(element) ||
        controller.rootElement?.contains(element)
      ) {
        return controller;
      }
    }

    return null;
  }

  unregisterSheet(controllerOrId) {
    if (!this.hasSheet(controllerOrId)) {
      return;
    }

    const id =
      typeof controllerOrId === "string" ? controllerOrId : controllerOrId.id;
    this.#controllers.delete(id);
    this.#syncGlobalListeners();
  }

  registerRoot(componentId, rootComponent) {
    if (!componentId) {
      return;
    }

    this.rootsByComponentId.set(componentId, rootComponent);
  }

  unregisterRoot(componentId, rootComponent) {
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

  getRootByComponentId(componentId) {
    return this.rootsByComponentId.get(componentId);
  }

  @action
  registerAutomaticLayerElement(element) {
    if (element && !this.#manualAutomaticLayerElements.has(element)) {
      this.#manualAutomaticLayerElements.add(element);
      this.recalculateInertOutside({ recoverFocus: true });
    }
  }

  @action
  unregisterAutomaticLayerElement(element) {
    if (element && this.#manualAutomaticLayerElements.delete(element)) {
      this.recalculateInertOutside({ recoverFocus: true });
    }
  }

  recalculateInertOutside({ recoverFocus = false } = {}) {
    cancel(this.recalculateInertTimeout);
    this.#recoverFocusOnNextRecalculation = recoverFocus;

    this.recalculateInertTimeout = schedule("afterRender", () => {
      this.recalculateInertTimeout = null;
      this.#recoverFocusOnNextRecalculation = false;
      this.#runInertOutsideRecalculation(recoverFocus);
    });
  }

  flushInertOutside() {
    const recoverFocus = this.#recoverFocusOnNextRecalculation;
    cancel(this.recalculateInertTimeout);
    this.recalculateInertTimeout = null;
    this.#recoverFocusOnNextRecalculation = false;
    this.#runInertOutsideRecalculation(recoverFocus);
  }

  cleanupInert() {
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

  consumeEscapeKey(event) {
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

  consumeClickOutside(event) {
    const target = event.target;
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

      const { view, rootElement, scrollContainer, backdrop } = sheet;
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

  setLayerFocusedLastBeforeShowing(sheetId, element) {
    if (sheetId) {
      this.#focusStateFor(sheetId).previousElement = element ?? null;
    }
  }

  captureLayerFocusedLastBeforeShowingFromActive(sheetId) {
    if (sheetId) {
      this.#focusStateFor(sheetId).previousElement ??= document.activeElement;
    }
  }

  captureLayerFocusWasInsideOnClose(sheetId, viewElement) {
    if (sheetId) {
      this.#focusStateFor(sheetId).focusWasInside = viewElement?.contains(
        document.activeElement
      );
    }
  }

  executeLayerDismissAutoFocus({ sheetId, viewElement, onDismissAutoFocus }) {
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
      const target = document.contains(state.previousElement)
        ? state.previousElement
        : document.body;
      target.focus({ preventScroll: true });
    }
  }

  clearLayerFocusState(sheetId) {
    this.#layerFocusState.delete(sheetId);
  }

  #focusStateFor(sheetId) {
    if (!this.#layerFocusState.has(sheetId)) {
      this.#layerFocusState.set(sheetId, {});
    }
    return this.#layerFocusState.get(sheetId);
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

  #collectFocusContainmentState(sheets) {
    const rootElements = new Set();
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

  #collectProtectedRootElements(rootElements) {
    return new Set([
      ...rootElements,
      ...document.querySelectorAll("[aria-live]"),
    ]);
  }

  #setupFocusContainment(rootElements, viewElement) {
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

  #targetIsInAutomaticLayer(target) {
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

  #moveFocusIfNecessary(rootElements, topmostSheet) {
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

  #applyInert(rootElements) {
    const rootElementsArray = [...rootElements];

    const treeWalker = document.createTreeWalker(
      document,
      NodeFilter.SHOW_ELEMENT,
      {
        acceptNode: (node) => {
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
      this.#makeElementInert(node);
      node = treeWalker.nextNode();
    }

    this.#setupMutationObserver(rootElements);
  }

  #makeElementInert(element) {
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

  #setupMutationObserver(rootElements) {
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

  #setupAutomaticLayerDetection(viewElement) {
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

  #scanAutomaticLayerElements(viewElement) {
    const detectedElements = new Set();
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

  #bodyChildForElement(element) {
    for (let parent = element; parent; parent = parent.parentElement) {
      if (parent.parentElement === document.body) {
        return parent;
      }
    }

    return null;
  }

  #isIgnoredAutomaticLayerElement(element) {
    return (
      element.tagName === "SCRIPT" ||
      element.matches("[data-d-sheet]") ||
      isCloneElement(element)
    );
  }

  #setsAreEqual(first, second) {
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

    const handlePointerDown = (event) => {
      run(() => {
        this.#pointerDownTarget = event.target;
      });
    };

    const handleClick = (event) => {
      run(() => this.consumeClickOutside(event));
    };

    const handleKeyDown = (event) => {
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
