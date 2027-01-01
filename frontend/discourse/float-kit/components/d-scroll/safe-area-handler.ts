import { action } from "@ember/object";
import { cancel, next, scheduleOnce } from "@ember/runloop";
import type { ScrollConfiguration } from "./controller.ts";
import { getFocusScrollBehavior } from "./focus-scroll-utils.ts";
import type DScrollView from "./view.gts";

interface SafeAreaOptions {
  scrollIntoPlace?: boolean;
  scrollBehavior?: ScrollBehavior;
  safeArea?: ScrollConfiguration["safeArea"];
}

export function waitForScrollEnd(
  element: HTMLElement,
  callback: () => void,
  timeout = 300
) {
  let timeoutId: ReturnType<typeof setTimeout>;
  let active = true;
  let lastScrollTop = element.scrollTop;

  function cleanup() {
    if (!active) {
      return;
    }

    active = false;
    clearTimeout(timeoutId);
    element.removeEventListener("scroll", onScroll);
  }

  function finish() {
    if (!active) {
      return;
    }

    cleanup();
    callback();
  }

  function onScroll() {
    const currentScrollTop = element.scrollTop;
    if (currentScrollTop > lastScrollTop) {
      finish();
      return;
    }
    lastScrollTop = currentScrollTop;
    clearTimeout(timeoutId);
    timeoutId = setTimeout(finish, timeout);
  }

  timeoutId = setTimeout(finish, timeout);
  element.addEventListener("scroll", onScroll);

  return cleanup;
}

export default class SafeAreaHandler {
  declare view: DScrollView;
  previousStartHeight = 0;
  previousEndHeight = 0;
  scrollEndCleanup: (() => void) | null = null;
  initialUpdateTask:
    | ReturnType<typeof scheduleOnce>
    | ReturnType<typeof next>
    | null = null;
  viewElement: HTMLElement | null = null;
  #resizeTimeout?: ReturnType<typeof setTimeout>;

  constructor(view: DScrollView) {
    this.view = view;
  }

  get isNeeded() {
    const { axis = "y", safeArea } = this.view.args;
    return axis === "y" && safeArea !== "none";
  }

  setup() {
    if (!this.isNeeded || !window.visualViewport) {
      return;
    }

    this.viewElement = this.view.viewElement;

    window.visualViewport.addEventListener("resize", this.handleResize);
    this.#listenForScroll();

    if (this.view.args.sheet) {
      this.initialUpdateTask = next(this, this.scheduleInitialUpdate);
    } else {
      this.scheduleInitialUpdate();
    }
  }

  @action
  scheduleInitialUpdate() {
    this.initialUpdateTask = scheduleOnce(
      "afterRender",
      this,
      this.runInitialUpdate
    );
  }

  @action
  runInitialUpdate() {
    this.initialUpdateTask = null;
    this.update();
  }

  @action
  handleScroll() {
    this.update();
  }

  @action
  handleResize() {
    this.view.viewElement?.removeEventListener("scroll", this.handleScroll);
    clearTimeout(this.#resizeTimeout);
    this.#resizeTimeout = setTimeout(() => {
      this.#resizeTimeout = setTimeout(() => this.#listenForScroll(), 200);
      this.update();
    }, 1);
  }

  cleanup() {
    this.cancelScrollEndWait();

    if (this.initialUpdateTask) {
      cancel(this.initialUpdateTask);
      this.initialUpdateTask = null;
    }

    window.visualViewport?.removeEventListener("resize", this.handleResize);
    this.viewElement?.removeEventListener("scroll", this.handleScroll);
    clearTimeout(this.#resizeTimeout);
    this.#resizeTimeout = undefined;
    if (this.viewElement) {
      this.#setSpacerHeights(0, 0);
    }
    this.viewElement = null;
  }

  cancelScrollEndWait() {
    this.scrollEndCleanup?.();
    this.scrollEndCleanup = null;
  }

  getViewBoundsWithBorder() {
    const viewElement = this.view.viewElement;
    if (!viewElement) {
      return { top: 0, bottom: 0 };
    }

    const rect = viewElement.getBoundingClientRect();
    const style = window.getComputedStyle(viewElement);

    return {
      top: rect.top + parseFloat(style.borderTopWidth),
      bottom: rect.bottom - parseFloat(style.borderBottomWidth),
    };
  }

  getVisualViewportBounds() {
    const visualViewport = window.visualViewport;
    if (!visualViewport) {
      return { top: 0, bottom: window.innerHeight };
    }

    const top = visualViewport.offsetTop;
    return {
      top,
      bottom: top + visualViewport.height,
    };
  }

  getSheetContentRestingBounds() {
    const sheet = this.view.args.sheet;
    const dimensions = sheet?.dimensions;
    const sheetView = sheet?.view;

    if (!dimensions || !sheetView) {
      return null;
    }

    const dimensionAxis = sheet.isVerticalTrack ? "travelAxis" : "crossAxis";
    const viewSize = dimensions.view?.[dimensionAxis]?.unitless;
    const contentSize = dimensions.content?.[dimensionAxis]?.unitless;

    if (!Number.isFinite(viewSize) || !Number.isFinite(contentSize)) {
      return null;
    }

    const { top: viewTop, bottom: viewBottom } =
      sheetView.getBoundingClientRect();
    const inset = (viewSize - contentSize) / 2;

    switch (sheet.contentPlacement) {
      case "left":
      case "right":
      case "center":
        return { top: viewTop + inset, bottom: viewBottom - inset };
      case "top":
        return { top: viewTop, bottom: viewBottom - 2 * inset };
      case "bottom":
        return { top: viewTop + 2 * inset, bottom: viewBottom };
      default:
        return null;
    }
  }

  getEffectiveViewBounds() {
    const viewBounds = this.getViewBoundsWithBorder();
    const sheet = this.view.args.sheet;

    if (!sheet) {
      return viewBounds;
    }

    const restingBounds = this.getSheetContentRestingBounds();
    const sheetContent = sheet.content;

    if (!restingBounds || !sheetContent) {
      return null;
    }

    const currentSheetBounds = sheetContent.getBoundingClientRect();

    return {
      top: restingBounds.top + (viewBounds.top - currentSheetBounds.top),
      bottom:
        restingBounds.bottom - (currentSheetBounds.bottom - viewBounds.bottom),
    };
  }

  update({
    scrollIntoPlace = true,
    scrollBehavior = getFocusScrollBehavior(),
    safeArea = this.view.args.safeArea,
  }: SafeAreaOptions = {}) {
    const { viewElement, controller } = this.view;
    if (!this.isNeeded || !viewElement) {
      return;
    }

    const { contentElement, startSpacerElement, endSpacerElement } = controller;
    if (!contentElement || !startSpacerElement || !endSpacerElement) {
      return;
    }

    const viewBounds = this.getEffectiveViewBounds();
    if (!viewBounds) {
      return;
    }

    const viewport =
      safeArea === undefined || safeArea === "visual-viewport"
        ? this.getVisualViewportBounds()
        : { top: 0, bottom: window.innerHeight };
    const startSpacerHeight = Math.max(viewport.top - viewBounds.top, 0);
    const endSpacerHeight = Math.max(viewBounds.bottom - viewport.bottom, 0);

    if (
      Math.abs(this.previousStartHeight - startSpacerHeight) < 1 &&
      Math.abs(this.previousEndHeight - endSpacerHeight) < 1
    ) {
      return;
    }

    this.cancelScrollEndWait();

    if (
      !scrollIntoPlace ||
      scrollBehavior !== "smooth" ||
      viewElement.scrollTop === 0
    ) {
      this.#setSpacerHeights(startSpacerHeight, endSpacerHeight);
      return;
    }

    const visibleBottom = Math.min(viewBounds.bottom, viewport.bottom);
    const offset = endSpacerElement.getBoundingClientRect().top - visibleBottom;
    const contentFits = viewElement.offsetHeight >= contentElement.offsetHeight;
    if (!contentFits && offset >= 0) {
      this.#setSpacerHeights(startSpacerHeight, endSpacerHeight);
      return;
    }

    if (this.view.keyboardHandler) {
      this.view.keyboardHandler.scrollTriggeredByFocus = true;
    }
    if (contentFits) {
      viewElement.scrollTo({ top: 0, behavior: scrollBehavior });
    } else {
      viewElement.scrollBy({ top: offset, behavior: scrollBehavior });
    }

    this.previousStartHeight = startSpacerHeight;
    this.previousEndHeight = endSpacerHeight;
    this.scrollEndCleanup = waitForScrollEnd(viewElement, () => {
      this.scrollEndCleanup = null;
      if (contentFits) {
        viewElement.scrollTo({ top: 0, behavior: "instant" });
      }
      this.#setSpacerHeights(startSpacerHeight, endSpacerHeight);
    });
  }

  #setSpacerHeights(start: number, end: number) {
    this.previousStartHeight = start;
    this.previousEndHeight = end;
    this.view.controller.updateSpacerHeights(start, end);
  }

  #listenForScroll() {
    this.view.viewElement?.addEventListener("scroll", this.handleScroll, {
      once: true,
    });
  }
}
