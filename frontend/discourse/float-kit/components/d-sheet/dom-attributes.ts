import { cancel } from "@ember/runloop";
import InlineStyles from "discourse/float-kit/lib/inline-styles";
import discourseLater from "discourse/lib/later";
import type Controller from "./controller.ts";

export default class DOMAttributes {
  #cancelOverflow?: (() => void) | null;
  #controller;
  readonly #swipeOutStyles = new Map<HTMLElement, InlineStyles>();

  constructor(controller: Controller) {
    this.#controller = controller;
  }

  setHidden() {
    const { view } = this.#controller;
    if (!view) {
      return;
    }

    const currentAttr = view.dataset.dSheet || "";
    const attributes = new Set(currentAttr.split(" ").filter(Boolean));
    attributes.add("hidden");
    view.dataset.dSheet = [...attributes].join(" ");
  }

  resetViewStyles() {
    for (const styles of this.#swipeOutStyles.values()) {
      styles.restoreAll();
    }
    this.#swipeOutStyles.clear();
  }

  hideForSwipeOut() {
    const { view, content, scrollContainer } = this.#controller;
    this.#applySwipeOutStyles(view, {
      "pointer-events": "none",
      opacity: "0",
      position: "fixed",
      top: "-100px",
      left: "-100px",
    });
    this.#applySwipeOutStyles(content, { "pointer-events": "none" });
    this.#applySwipeOutStyles(scrollContainer, {
      width: "1px",
      height: "1px",
      "clip-path": "inset(0)",
    });
  }

  disableScrollSnap() {
    this.#controller.scrollContainer?.style.setProperty(
      "scroll-snap-type",
      "none",
      "important"
    );
  }

  enableScrollSnap() {
    this.#controller.scrollContainer?.style.removeProperty("scroll-snap-type");
  }

  temporarilyHideOverflow(duration: number) {
    const { scrollContainer } = this.#controller;
    if (!scrollContainer) {
      return;
    }

    this.#cancelOverflow?.();
    const styles = new InlineStyles(scrollContainer.style);
    styles.set("overflow", "hidden");

    const restore = () => {
      this.#cancelOverflow = null;
      styles.restore("overflow");
    };
    const timer = discourseLater(restore, duration);
    this.#cancelOverflow = () => {
      cancel(timer);
      restore();
    };
  }

  cleanup() {
    this.#cancelOverflow?.();
    this.resetViewStyles();
  }

  #applySwipeOutStyles(
    element: HTMLElement | null,
    properties: Record<string, string>
  ) {
    if (!element) {
      return;
    }

    let styles = this.#swipeOutStyles.get(element);
    if (!styles) {
      styles = new InlineStyles(element.style);
      this.#swipeOutStyles.set(element, styles);
    }

    for (const [property, value] of Object.entries(properties)) {
      styles.set(property, value, "important");
    }
  }
}
