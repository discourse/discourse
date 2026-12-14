import { isCloneElement } from "discourse/float-kit/lib/utils";
import { getScrollBehavior, isKeyboardVisible } from "discourse/lib/utilities";
import { capabilities } from "discourse/services/capabilities";
import isTextInput from "./is-text-input.ts";
import type DScrollView from "./view.gts";

export default class KeyboardFocusHandler {
  declare view: DScrollView;
  keyboardAlreadyOpen = false;
  scrollTriggeredByFocus = false;
  focusedElement: HTMLElement | null = null;
  elementTop = 0;
  elementBottom = 0;
  scrollPortTop = 0;
  scrollPortBottom = 0;
  resizeHandler: (() => void) | null = null;
  #resizeTimeout: ReturnType<typeof setTimeout> | null = null;

  constructor(view: DScrollView) {
    this.view = view;
  }

  handleFocus(
    event: FocusEvent,
    shouldScrollIntoView: boolean | null | undefined
  ) {
    const target = event.target;
    if (
      !this.view.viewElement ||
      !isTextInput(target) ||
      isCloneElement(target)
    ) {
      return;
    }

    this.#stopListening();

    const elementRect = target.getBoundingClientRect();
    this.focusedElement = target;
    this.elementTop = elementRect.top;
    this.elementBottom = elementRect.bottom;

    const viewBounds = this.view.getViewBoundsWithBorder();
    this.scrollPortTop = viewBounds.top;
    this.scrollPortBottom = viewBounds.bottom;

    this.resizeHandler = () => {
      clearTimeout(this.#resizeTimeout!);
      if (!isKeyboardVisible()) {
        return;
      }

      this.keyboardAlreadyOpen = true;

      const viewport = this.view.getVisualViewportBounds();

      this.view.updateSafeArea({ scrollIntoPlace: false });

      if (shouldScrollIntoView) {
        this.#scrollIntoView(viewport);
      }

      this.#stopListening();
    };

    const alreadyOpen = this.keyboardAlreadyOpen;
    if (alreadyOpen) {
      this.resizeHandler();
    }

    window.visualViewport?.addEventListener("resize", this.resizeHandler);
    this.#resizeTimeout = setTimeout(() => {
      this.#stopListening();
      if (!alreadyOpen) {
        this.resizeHandler!();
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

    this.keyboardAlreadyOpen = false;

    this.view.updateSafeArea({
      safeArea: this.view.args.safeArea === "none" ? "none" : "layout-viewport",
    });

    this.#stopListening();
    this.focusedElement = null;
  }

  cleanup() {
    this.#stopListening();
    this.focusedElement = null;
    this.keyboardAlreadyOpen = false;
    this.scrollTriggeredByFocus = false;
  }

  #scrollIntoView(viewport: { top: number; bottom: number }) {
    const scrollContainer = this.view.viewElement;
    if (!scrollContainer || !this.focusedElement) {
      return;
    }

    const scrollMarginTop = 64;
    const scrollMarginBottom = capabilities.isAndroid ? 102 : 54;

    const visibleTop = Math.max(this.scrollPortTop, viewport.top);
    const visibleBottom = Math.min(this.scrollPortBottom, viewport.bottom);

    const spaceAbove = this.elementTop - visibleTop;
    const spaceBelow = visibleBottom - this.elementBottom;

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
        behavior: getScrollBehavior(),
      });
    }
  }

  #stopListening() {
    clearTimeout(this.#resizeTimeout!);
    this.#resizeTimeout = null;
    if (this.resizeHandler) {
      window.visualViewport?.removeEventListener("resize", this.resizeHandler);
    }
  }
}
