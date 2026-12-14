import { i18n } from "discourse-i18n";
import mergeSheetAttributes from "../../modifiers/merge-sheet-attributes.js";
import outletAnimationModifier from "./outlet-animation-modifier.ts";
import SheetActionBase from "./sheet-action-base.ts";

export default class Handle extends SheetActionBase {
  get defaultAction() {
    return "step";
  }

  get isDisabled() {
    const detents = this.sheet?.detents;
    return detents?.length === 1 && this.actionType !== "dismiss";
  }

  get defaultText() {
    return i18n(
      this.actionType === "dismiss" ? "d_sheet.dismiss" : "d_sheet.cycle"
    );
  }

  get ariaExpanded() {
    if (this.actionType === "dismiss") {
      return this.sheet?.isPresented ? "true" : "false";
    }

    return undefined;
  }

  <template>
    <button
      aria-controls={{this.sheetId}}
      aria-expanded={{this.ariaExpanded}}
      disabled={{this.isDisabled}}
      type="button"
      ...attributes
      {{on "click" this.handleClick}}
      {{outletAnimationModifier this.sheet @travelAnimation @stackingAnimation}}
      {{mergeSheetAttributes
        "outlet"
        "trigger"
        "touch-target-expander"
        "handle"
        (if this.sheet.isStackAnimating "animating")
      }}
    >
      <span class="sr-only">
        {{#if (has-block)}}
          {{yield}}
        {{else}}
          {{this.defaultText}}
        {{/if}}
      </span>
    </button>
  </template>
}
