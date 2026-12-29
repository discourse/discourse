import { isCloneElement } from "discourse/float-kit/lib/utils";
import { capabilities } from "discourse/services/capabilities";
import {
  getFocusScrollBehavior,
  isKeyboardVisible,
} from "./focus-scroll-utils.ts";
import isTextInput from "./is-text-input.ts";
import type DScrollView from "./view.gts";

type Bounds = { top: number; bottom: number };

export default class KeyboardFocusHandler {
  scrollTriggeredByFocus = false;

  #view;
  #keyboardAlreadyOpen = false;
  #resizeHandler?: () => void;
  #resizeTimeout?: ReturnType<typeof setTimeout>;

  constructor(view: DScrollView) {
    this.#view = view;
  }

  handleFocus(
    event: FocusEvent,
    shouldScrollIntoView: boolean | null | undefined
  ) {
    const target = event.target;
    if (
      !this.#view.viewElement ||
      !isTextInput(target) ||
      isCloneElement(target)
    ) {
      return;
    }

    this.#stopListening();

    const elementRect = target.getBoundingClientRect();
    const viewBounds = this.#view.getViewBoundsWithBorder();

    const handleResize = () => {
      if (!isKeyboardVisible()) {
        return;
      }

      this.#keyboardAlreadyOpen = true;

      const viewport = this.#view.getVisualViewportBounds();

      this.#view.updateSafeArea({ scrollIntoPlace: false });

      if (shouldScrollIntoView) {
        this.#scrollIntoView(elementRect, viewBounds, viewport);
      }

      this.#stopListening();
    };

    const alreadyOpen = this.#keyboardAlreadyOpen;
    if (alreadyOpen) {
      handleResize();
    }

    this.#resizeHandler = handleResize;
    window.visualViewport?.addEventListener("resize", handleResize);
    this.#resizeTimeout = setTimeout(() => {
      this.#stopListening();
      if (!alreadyOpen) {
        handleResize();
      }
    }, 900);
  }

  handleBlur({ target, relatedTarget }: FocusEvent) {
    if (
      !isTextInput(target) ||
      isCloneElement(target) ||
      isTextInput(relatedTarget)
    ) {
      return;
    }

    this.#keyboardAlreadyOpen = false;

    this.#view.updateSafeArea({
      safeArea:
        this.#view.args.safeArea === "none" ? "none" : "layout-viewport",
    });

    this.#stopListening();
  }

  cleanup() {
    this.#stopListening();
    this.#keyboardAlreadyOpen = false;
    this.scrollTriggeredByFocus = false;
  }

  #scrollIntoView(element: Bounds, view: Bounds, viewport: Bounds) {
    const scrollContainer = this.#view.viewElement;
    if (!scrollContainer) {
      return;
    }

    const scrollMarginTop = 64;
    const scrollMarginBottom = capabilities.isAndroid ? 102 : 54;

    const visibleTop = Math.max(view.top, viewport.top);
    const visibleBottom = Math.min(view.bottom, viewport.bottom);

    const spaceAbove = element.top - visibleTop;
    const spaceBelow = visibleBottom - element.bottom;

    let scrollDelta = 0;
    if (spaceAbove < scrollMarginTop) {
      scrollDelta = Math.max(
        -scrollContainer.scrollTop,
        spaceAbove - scrollMarginTop
      );
    } else if (spaceBelow < scrollMarginBottom) {
      const maxScroll =
        scrollContainer.scrollHeight -
        scrollContainer.clientHeight -
        scrollContainer.scrollTop;
      scrollDelta = Math.min(maxScroll, scrollMarginBottom - spaceBelow);
    }
    if (scrollDelta !== 0) {
      this.scrollTriggeredByFocus = true;
      scrollContainer.scrollBy({
        top: scrollDelta,
        behavior: getFocusScrollBehavior(),
      });
    }
  }

  #stopListening() {
    clearTimeout(this.#resizeTimeout);
    this.#resizeTimeout = undefined;
    if (this.#resizeHandler) {
      window.visualViewport?.removeEventListener("resize", this.#resizeHandler);
      this.#resizeHandler = undefined;
    }
  }
}
