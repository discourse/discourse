import DButton from "discourse/ui-kit/d-button";
import mergeSheetAttributes from "../../modifiers/merge-sheet-attributes.ts";
import outletAnimationModifier from "./outlet-animation-modifier.ts";
import SheetActionBase from "./sheet-action-base.ts";

export default class Trigger extends SheetActionBase {
  get ariaHasPopup() {
    const role = this.sheet?.role;
    const isDialogRole = role === "dialog" || role === "alertdialog";
    return isDialogRole && this.actionType === "present" ? "dialog" : undefined;
  }

  get ariaExpanded() {
    const actionType = this.actionType;
    if (actionType === "present" || actionType === "dismiss") {
      return this.sheet?.isPresented ? "true" : "false";
    }
    return undefined;
  }

  executeAction(event: MouseEvent) {
    if (this.actionType !== "present") {
      return super.executeAction();
    }

    this.sheet?.setPreviouslyFocusedElement(
      event.currentTarget as Element | null
    );
    if (this.root) {
      this.root.present();
    } else {
      this.sheet?.requestPresent();
    }
  }

  <template>
    <DButton
      aria-controls={{this.sheetId}}
      aria-expanded={{this.ariaExpanded}}
      aria-haspopup={{this.ariaHasPopup}}
      class="btn-default"
      ...attributes
      {{on "click" this.handleClick}}
      {{outletAnimationModifier this.sheet @travelAnimation @stackingAnimation}}
      {{mergeSheetAttributes
        "outlet"
        "trigger"
        "touch-target-expander"
        (if this.sheet.isStackAnimating "animating")
      }}
    >
      {{yield}}
    </DButton>
  </template>
}
