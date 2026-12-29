import { processBehavior } from "discourse/float-kit/lib/behavior-handler";
import type Controller from "./controller.ts";
import { tryFocus } from "./focus-containment.ts";
import { getTabbableElements } from "./focus-utils.ts";

const AUTOFOCUS_SKIP_SELECTOR = "[data-d-sheet~='scroll-container']";
const SCROLL_CONTAINER_SELECTOR = "[data-d-scroll~='scroll-container']";

export default class FocusManagement {
  controller;

  constructor(controller: Controller) {
    this.controller = controller;
  }

  get #view() {
    return this.controller.view;
  }

  get #layerStore() {
    return this.controller.sheetRegistry?.sheetLayerStore;
  }

  setPreviouslyFocusedElement(element: Element | null) {
    this.#layerStore?.setLayerFocusedLastBeforeShowing(
      this.controller.id,
      element
    );
  }

  captureFocusWasInsideOnClose() {
    this.#layerStore?.captureLayerFocusWasInsideOnClose(
      this.controller.id,
      this.#view
    );
  }

  capturePreviouslyFocusedElement() {
    this.#layerStore?.captureLayerFocusedLastBeforeShowingFromActive(
      this.controller.id
    );
  }

  executeAutoFocusOnPresent() {
    const behavior = processBehavior({
      nativeEvent: null,
      defaultBehavior: { focus: true },
      handler: this.controller.onPresentAutoFocus,
    });

    const view = this.#view;
    if (!behavior.focus || !view) {
      return;
    }

    // A control may decline focus or redirect it to another element.
    const previous = document.activeElement;
    const focus = (element: Element) =>
      tryFocus(element) || document.activeElement !== previous;
    const scrollContainers: Element[] = [];
    for (const element of getTabbableElements(view)) {
      if (element.matches(AUTOFOCUS_SKIP_SELECTOR)) {
        continue;
      }
      if (element.matches(SCROLL_CONTAINER_SELECTOR)) {
        scrollContainers.push(element);
      } else if (focus(element)) {
        return;
      }
    }
    if (!scrollContainers.some(focus)) {
      tryFocus(view);
    }
  }

  executeAutoFocusOnDismiss() {
    this.#layerStore?.executeLayerDismissAutoFocus({
      sheetId: this.controller.id,
      viewElement: this.#view,
      onDismissAutoFocus: this.controller.onDismissAutoFocus,
    });
  }

  cleanup() {
    this.#layerStore?.clearLayerFocusState(this.controller.id);
  }
}
