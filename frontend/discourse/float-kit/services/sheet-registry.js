import Service, { service } from "@ember/service";
import { getAllTabbableElements } from "discourse/float-kit/components/d-sheet/focus-utils";
import InlineStyles from "discourse/float-kit/lib/inline-styles";

const FIXED_ELEMENT_SELECTOR = '[data-d-sheet~="view"]';

export default class SheetRegistry extends Service {
  @service sheetLayerStore;

  scrollLockCount = 0;
  savedScrollPosition = [0, 0];
  scrollLockCleanup = null;
  scrollbarCompensation = null;
  resizeTimeout = null;
  controllersWithScrollLock = new Set();
  #deactivatedViewState = new WeakMap();
  #scrollLockStyles = new Map();

  willDestroy() {
    super.willDestroy();

    this.sheetLayerStore.cleanupInert();
    if (this.scrollLockCount > 0 || this.scrollLockCleanup) {
      this.#disableScrollLock();
    }
    this.scrollLockCount = 0;
    this.controllersWithScrollLock.clear();
  }

  get isResizing() {
    return this.resizeTimeout !== null;
  }

  register(controller) {
    if (this.sheetLayerStore.hasSheet(controller)) {
      return;
    }

    this.sheetLayerStore.registerSheet(controller);

    this.updateScrollLock(controller, controller.inertOutside);

    if (controller.view) {
      this.#syncView(controller, controller.view);
    }

    this.sheetLayerStore.recalculateInertOutside();
  }

  unregister(controller) {
    if (!this.sheetLayerStore.hasSheet(controller)) {
      return;
    }

    this.#deactivateView(controller.view);
    controller.view?.removeAttribute("aria-modal");

    this.updateScrollLock(controller, false);
    this.sheetLayerStore.unregisterSheet(controller.id);
    this.sheetLayerStore.recalculateInertOutside();
  }

  updateScrollLock(controller, shouldLock) {
    const hasLock = this.controllersWithScrollLock.has(controller.id);

    if (shouldLock && !hasLock) {
      this.applyScrollLock();
      this.controllersWithScrollLock.add(controller.id);
    } else if (!shouldLock && hasLock) {
      this.removeScrollLock();
      this.controllersWithScrollLock.delete(controller.id);
    }
  }

  updateInertOutside(controller, inertOutside) {
    if (!this.sheetLayerStore.hasSheet(controller)) {
      return;
    }

    const becameInert =
      Boolean(inertOutside) &&
      !this.controllersWithScrollLock.has(controller.id);
    this.updateScrollLock(controller, inertOutside);

    if (controller.view) {
      this.#syncView(controller, controller.view, inertOutside);
    }

    this.sheetLayerStore.recalculateInertOutside({
      recoverFocus: becameInert,
    });
  }

  viewRegistered(controller, view) {
    if (!this.sheetLayerStore.hasSheet(controller)) {
      this.#applyScrollbarCompensation(view);
      view.removeAttribute("aria-modal");
      return;
    }

    this.#syncView(controller, view);
    this.sheetLayerStore.recalculateInertOutside();
  }

  findContainingSheet(element, excludedController) {
    return this.sheetLayerStore.findContainingSheet(
      element,
      excludedController
    );
  }

  applyScrollLock() {
    if (this.scrollLockCount === 0) {
      this.#enableScrollLock();
    }
    this.scrollLockCount++;
  }

  removeScrollLock() {
    if (this.scrollLockCount > 0) {
      this.scrollLockCount--;
      if (this.scrollLockCount === 0) {
        this.#disableScrollLock();
      }
    }
  }

  #enableScrollLock() {
    this.savedScrollPosition = [window.scrollX, window.scrollY];

    const root = document.documentElement;
    const { scrollbarGutter } = getComputedStyle(root);
    const xScrollbarThickness = scrollbarGutter?.includes("stable")
      ? 0
      : window.innerWidth - root.clientWidth;
    const yScrollbarThickness = window.innerHeight - root.clientHeight;
    this.scrollbarCompensation = {
      x: `${xScrollbarThickness}px`,
      y: `${yScrollbarThickness}px`,
    };

    const bodyStyles = this.#scrollLockStylesFor(document.body);
    bodyStyles.set("overflow", "hidden");
    document.querySelectorAll(FIXED_ELEMENT_SELECTOR).forEach((element) => {
      this.#applyScrollbarCompensation(element);
    });
    if (xScrollbarThickness > 0) {
      bodyStyles.set("padding-right", this.scrollbarCompensation.x);
    }
    bodyStyles.set("padding-bottom", this.scrollbarCompensation.y);

    const handleResize = () => {
      clearTimeout(this.resizeTimeout);
      this.resizeTimeout = setTimeout(() => {
        this.resizeTimeout = null;
      }, 50);
    };

    const handleScroll = () => {
      if (!this.isResizing) {
        window.scrollTo(...this.savedScrollPosition);
      }
    };

    window.addEventListener("resize", handleResize);
    window.addEventListener("scroll", handleScroll, { passive: false });

    this.scrollLockCleanup = () => {
      window.removeEventListener("resize", handleResize);
      window.removeEventListener("scroll", handleScroll);
    };
  }

  #disableScrollLock() {
    for (const styles of this.#scrollLockStyles.values()) {
      styles.restoreAll();
    }
    this.#scrollLockStyles.clear();
    this.scrollbarCompensation = null;

    this.scrollLockCleanup?.();
    this.scrollLockCleanup = null;

    clearTimeout(this.resizeTimeout);
    this.resizeTimeout = null;
  }

  #syncView(controller, view, inertOutside = controller.inertOutside) {
    this.#restoreView(view);

    this.#applyScrollbarCompensation(view);

    if (inertOutside) {
      view.setAttribute("aria-modal", "true");
    } else {
      view.removeAttribute("aria-modal");
    }
  }

  #deactivateView(view) {
    if (!view) {
      return;
    }

    let state = this.#deactivatedViewState.get(view);
    if (!state) {
      const tabIndexes = new Map();

      for (const element of getAllTabbableElements(view)) {
        tabIndexes.set(element, element.getAttribute("tabindex"));
        element.tabIndex = -1;
      }

      state = {
        ariaHidden: view.getAttribute("aria-hidden"),
        tabIndexes,
      };
      this.#deactivatedViewState.set(view, state);
    }

    view.setAttribute("aria-hidden", "true");
  }

  #restoreView(view) {
    const state = this.#deactivatedViewState.get(view);
    if (!state) {
      return;
    }

    if (view.getAttribute("aria-hidden") === "true") {
      if (state.ariaHidden === null) {
        view.removeAttribute("aria-hidden");
      } else {
        view.setAttribute("aria-hidden", state.ariaHidden);
      }
    }

    for (const [element, tabIndex] of state.tabIndexes) {
      if (element.getAttribute("tabindex") !== "-1") {
        continue;
      }

      if (tabIndex === null) {
        element.removeAttribute("tabindex");
      } else {
        element.setAttribute("tabindex", tabIndex);
      }
    }

    this.#deactivatedViewState.delete(view);
  }

  #applyScrollbarCompensation(element) {
    if (!this.scrollbarCompensation) {
      return;
    }

    const styles = this.#scrollLockStylesFor(element);
    const { x, y } = this.scrollbarCompensation;
    styles.set("--x-collapsed-scrollbar-thickness", x);
    styles.set("--y-collapsed-scrollbar-thickness", y);
  }

  #scrollLockStylesFor(element) {
    let styles = this.#scrollLockStyles.get(element);
    if (!styles) {
      styles = new InlineStyles(element.style);
      this.#scrollLockStyles.set(element, styles);
    }

    return styles;
  }
}
