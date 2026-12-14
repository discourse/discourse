import { cancel } from "@ember/runloop";
import InlineStyles from "discourse/float-kit/lib/inline-styles";
import discourseLater from "discourse/lib/later";
import type Controller from "./controller.ts";

export default class DOMAttributes {
  #cancelOverflow?: (() => void) | null;
  #controller;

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
    const { view } = this.#controller;
    if (!view) {
      return;
    }

    view.style.removeProperty("pointer-events");
    view.style.removeProperty("opacity");
  }

  hideForSwipeOut() {
    const { view, content, scrollContainer } = this.#controller;
    if (view) {
      view.style.setProperty("pointer-events", "none", "important");
      view.style.setProperty("opacity", "0", "important");
      view.style.setProperty("position", "fixed", "important");
      view.style.setProperty("top", "-100px", "important");
      view.style.setProperty("left", "-100px", "important");
    }

    content?.style.setProperty("pointer-events", "none", "important");

    if (scrollContainer) {
      scrollContainer.style.setProperty("width", "1px", "important");
      scrollContainer.style.setProperty("height", "1px", "important");
      scrollContainer.style.setProperty("clip-path", "inset(0)", "important");
    }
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
  }
}
