import Service, { service } from "@ember/service";
import type Controller from "discourse/float-kit/components/d-sheet/controller";
import { getAllTabbableElements } from "discourse/float-kit/components/d-sheet/focus-utils";
import InlineStyles from "discourse/float-kit/lib/inline-styles";
import type SheetLayerStoreService from "discourse/float-kit/services/sheet-layer-store";

const FIXED_ELEMENT_SELECTOR = '[data-d-sheet~="view"]';

function restoreAttribute(
  element: Element,
  name: string,
  value: string | null
): void {
  if (value === null) {
    element.removeAttribute(name);
  } else {
    element.setAttribute(name, value);
  }
}

/** Coordinates page scrolling and accessibility across active and retained sheet views. */
export default class SheetRegistry extends Service {
  @service declare sheetLayerStore: SheetLayerStoreService;

  #scrollLocks = new Set<string>();
  #scrollLockCleanup?: () => void;
  #scrollbarCompensation?: { x: string; y: string };
  #deactivatedViewState = new WeakMap<
    HTMLElement,
    {
      ariaHidden: string | null;
      tabIndexes: Map<Element, string | null>;
    }
  >();
  #scrollLockStyles = new Map<HTMLElement, InlineStyles>();

  willDestroy(): void {
    super.willDestroy();

    this.sheetLayerStore.cleanupInert();
    this.#disableScrollLock();
    this.#scrollLocks.clear();
  }

  /** Activate a sheet, even if its view has yet to mount. */
  register(controller: Controller): void {
    if (this.sheetLayerStore.hasSheet(controller)) {
      return;
    }

    this.sheetLayerStore.registerSheet(controller);

    this.#updateScrollLock(controller.id, controller.inertOutside);
    this.#syncView(controller.view, controller.inertOutside);
    this.sheetLayerStore.recalculateInertOutside();
  }

  /** Release the page while keeping the exiting view out of the tab order. */
  unregister(controller: Controller): void {
    if (!this.sheetLayerStore.hasSheet(controller)) {
      return;
    }

    this.#deactivateView(controller.view);
    this.#updateScrollLock(controller.id, false);
    this.sheetLayerStore.unregisterSheet(controller.id);
    this.sheetLayerStore.recalculateInertOutside();
  }

  /** Restore focus inside the sheet if it becomes modal while open. */
  updateInertOutside(controller: Controller, inertOutside: boolean): void {
    if (!this.sheetLayerStore.hasSheet(controller)) {
      return;
    }

    const recoverFocus =
      Boolean(inertOutside) && !this.#scrollLocks.has(controller.id);
    this.#updateScrollLock(controller.id, inertOutside);
    this.#syncView(controller.view, inertOutside);
    this.sheetLayerStore.recalculateInertOutside({ recoverFocus });
  }

  /** Initialize keyboard navigation and scroll compensation for a mounted view. */
  viewRegistered(controller: Controller, view: HTMLElement): void {
    // Browsers can insert an empty scroll container into the tab order before the focus guard.
    view
      .querySelector(":scope > [data-d-sheet~='secondary-scroll-trap']")
      ?.setAttribute("tabindex", "-1");

    if (!this.sheetLayerStore.hasSheet(controller)) {
      this.#applyScrollbarCompensation(view);
      view.removeAttribute("aria-modal");
      return;
    }

    this.#syncView(view, controller.inertOutside);
    this.sheetLayerStore.recalculateInertOutside();
  }

  /** Find the nearest active ancestor without matching the sheet itself. */
  findContainingSheet(
    element: Element | null,
    excludedController?: Controller
  ): Controller | null {
    return this.sheetLayerStore.findContainingSheet(
      element,
      excludedController
    );
  }

  #updateScrollLock(id: string, shouldLock: boolean) {
    if (shouldLock) {
      if (!this.#scrollLocks.size) {
        this.#enableScrollLock();
      }
      this.#scrollLocks.add(id);
    } else if (this.#scrollLocks.delete(id) && !this.#scrollLocks.size) {
      this.#disableScrollLock();
    }
  }

  #enableScrollLock() {
    const { scrollX, scrollY } = window;
    const root = document.documentElement;
    const { scrollbarGutter } = getComputedStyle(root);
    const xScrollbarThickness = scrollbarGutter?.includes("stable")
      ? 0
      : window.innerWidth - root.clientWidth;
    const yScrollbarThickness = window.innerHeight - root.clientHeight;
    this.#scrollbarCompensation = {
      x: `${xScrollbarThickness}px`,
      y: `${yScrollbarThickness}px`,
    };

    const { paddingRight, paddingBottom } = getComputedStyle(document.body);
    const bodyStyles = this.#scrollLockStylesFor(document.body);
    bodyStyles.set("overflow", "hidden");
    if (xScrollbarThickness > 0) {
      bodyStyles.set(
        "padding-right",
        `${parseFloat(paddingRight) + xScrollbarThickness}px`
      );
    }
    if (yScrollbarThickness > 0) {
      bodyStyles.set(
        "padding-bottom",
        `${parseFloat(paddingBottom) + yScrollbarThickness}px`
      );
    }

    for (const element of document.querySelectorAll<HTMLElement>(
      FIXED_ELEMENT_SELECTOR
    )) {
      this.#applyScrollbarCompensation(element);
    }

    let resizeTimeout: ReturnType<typeof setTimeout> | undefined;
    const handleResize = () => {
      clearTimeout(resizeTimeout);
      resizeTimeout = setTimeout(() => {
        resizeTimeout = undefined;
      }, 50);
    };

    const handleScroll = () => {
      if (resizeTimeout === undefined) {
        window.scrollTo(scrollX, scrollY);
      }
    };

    window.addEventListener("resize", handleResize);
    window.addEventListener("scroll", handleScroll, { passive: false });

    this.#scrollLockCleanup = () => {
      window.removeEventListener("resize", handleResize);
      window.removeEventListener("scroll", handleScroll);
      clearTimeout(resizeTimeout);
    };
  }

  #disableScrollLock() {
    for (const styles of this.#scrollLockStyles.values()) {
      styles.restoreAll();
    }
    this.#scrollLockStyles.clear();
    this.#scrollbarCompensation = undefined;
    this.#scrollLockCleanup?.();
    this.#scrollLockCleanup = undefined;
  }

  #syncView(view: HTMLElement | null, inertOutside: boolean) {
    if (!view) {
      return;
    }

    this.#restoreView(view);
    this.#applyScrollbarCompensation(view);

    if (inertOutside) {
      view.setAttribute("aria-modal", "true");
    } else {
      view.removeAttribute("aria-modal");
    }
  }

  #deactivateView(view: HTMLElement | null) {
    if (!view) {
      return;
    }

    if (!this.#deactivatedViewState.has(view)) {
      const tabIndexes = new Map<Element, string | null>();

      for (const element of getAllTabbableElements(view)) {
        tabIndexes.set(element, element.getAttribute("tabindex"));
        element.tabIndex = -1;
      }

      this.#deactivatedViewState.set(view, {
        ariaHidden: view.getAttribute("aria-hidden"),
        tabIndexes,
      });
    }

    view.setAttribute("aria-hidden", "true");
    view.removeAttribute("aria-modal");
  }

  #restoreView(view: HTMLElement) {
    const state = this.#deactivatedViewState.get(view);
    if (!state) {
      return;
    }

    if (view.getAttribute("aria-hidden") === "true") {
      restoreAttribute(view, "aria-hidden", state.ariaHidden);
    }

    for (const [element, tabIndex] of state.tabIndexes) {
      if (element.getAttribute("tabindex") === "-1") {
        restoreAttribute(element, "tabindex", tabIndex);
      }
    }

    this.#deactivatedViewState.delete(view);
  }

  #applyScrollbarCompensation(element: HTMLElement) {
    if (!this.#scrollbarCompensation) {
      return;
    }

    const styles = this.#scrollLockStylesFor(element);
    const { x, y } = this.#scrollbarCompensation;
    styles.set("--x-collapsed-scrollbar-thickness", x);
    styles.set("--y-collapsed-scrollbar-thickness", y);
  }

  #scrollLockStylesFor(element: HTMLElement) {
    let styles = this.#scrollLockStyles.get(element);
    if (!styles) {
      styles = new InlineStyles(element.style);
      this.#scrollLockStyles.set(element, styles);
    }

    return styles;
  }
}
