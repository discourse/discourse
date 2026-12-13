import { registerDestructor } from "@ember/destroyable";
import { service } from "@ember/service";
import Modifier from "ember-modifier";
import type SheetLayerStoreService from "discourse/float-kit/services/sheet-layer-store";

/** Keep a portal interactive while a sheet makes the rest of the page inert. */
export default class RegisterSheetLayer extends Modifier<{
  Element: HTMLElement;
}> {
  @service declare sheetLayerStore: SheetLayerStoreService;

  modify(element: HTMLElement): void {
    const { sheetLayerStore } = this;
    sheetLayerStore.registerAutomaticLayerElement(element);
    registerDestructor(this, () =>
      sheetLayerStore.unregisterAutomaticLayerElement(element)
    );
  }
}
