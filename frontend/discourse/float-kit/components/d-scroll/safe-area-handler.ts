import { action } from "@ember/object";
import { cancel, next, scheduleOnce } from "@ember/runloop";
import { getScrollBehavior } from "discourse/lib/utilities";
import type { ScrollConfiguration } from "./controller.ts";
import type DScrollView from "./view.gts";

export interface SafeAreaOptions {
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
  updateTimeout: ReturnType<typeof setTimeout> | null = null;
  readdListenerTimeout: ReturnType<typeof setTimeout> | null = null;
  scrollEndCleanup: (() => void) | null = null;
  initialUpdateTask:
    | ReturnType<typeof scheduleOnce>
    | ReturnType<typeof next>
    | null = null;
  viewElement: HTMLElement | null = null;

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
    this.viewElement?.addEventListener("scroll", this.handleScroll, {
      once: true,
    });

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
    clearTimeout(this.updateTimeout!);
    clearTimeout(this.readdListenerTimeout!);
    this.updateTimeout = setTimeout(() => {
      this.update();

      this.readdListenerTimeout = setTimeout(() => {
        this.view.viewElement?.addEventListener("scroll", this.handleScroll, {
          once: true,
        });
      }, 200);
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
    clearTimeout(this.updateTimeout!);
    clearTimeout(this.readdListenerTimeout!);
    this.updateTimeout = null;
    this.readdListenerTimeout = null;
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
    // TODO(typescript-pending): Controller infers view as null.
    const sheetView = sheet?.view as HTMLElement | null | undefined;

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
    // TODO(typescript-pending): Controller infers content as null.
    const sheetContent = sheet.content as HTMLElement | null;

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
    scrollBehavior = getScrollBehavior(),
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
    const startSpacerHeight = Math.max(-(viewBounds.top + viewport.top), 0);
    const endSpacerHeight = Math.max(viewBounds.bottom - viewport.bottom, 0);

    if (
      Math.abs(this.previousStartHeight - startSpacerHeight) < 1 &&
      Math.abs(this.previousEndHeight - endSpacerHeight) < 1
    ) {
      return;
    }

    this.cancelScrollEndWait();

    const setSpacerHeights = () => {
      this.previousStartHeight = startSpacerHeight;
      this.previousEndHeight = endSpacerHeight;
      controller.updateSpacerHeights(startSpacerHeight, endSpacerHeight);
    };

    if (!scrollIntoPlace || scrollBehavior !== "smooth") {
      setSpacerHeights();
      return;
    }

    const visibleBottom = Math.min(viewBounds.bottom, viewport.bottom);
    const offset = endSpacerElement.getBoundingClientRect().top - visibleBottom;
    const contentFits = viewElement.offsetHeight >= contentElement.offsetHeight;
    if (!contentFits && offset >= 0) {
      setSpacerHeights();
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

    this.previousEndHeight = endSpacerHeight;
    this.scrollEndCleanup = waitForScrollEnd(viewElement, () => {
      this.scrollEndCleanup = null;
      if (contentFits) {
        viewElement.scrollTo({ top: 0, behavior: "instant" });
      }
      setSpacerHeights();
    });
  }
}
