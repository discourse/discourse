import { processBehavior } from "discourse/float-kit/lib/behavior-handler";
import type Controller from "./controller.ts";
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

  findAutoFocusTarget() {
    if (!this.#view) {
      return null;
    }

    const tabbable = getTabbableElements(this.#view).filter(
      (element) => !element.matches(AUTOFOCUS_SKIP_SELECTOR)
    );
    return (
      tabbable.find((element) => !element.matches(SCROLL_CONTAINER_SELECTOR)) ??
      tabbable[0] ??
      this.#view
    );
  }

  executeAutoFocusOnPresent() {
    const behavior = processBehavior({
      nativeEvent: null,
      defaultBehavior: { focus: true },
      handler: this.controller.onPresentAutoFocus,
    });

    if (behavior.focus) {
      this.findAutoFocusTarget()?.focus({ preventScroll: true });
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
