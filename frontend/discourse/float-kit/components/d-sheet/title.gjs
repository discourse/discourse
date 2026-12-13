import mergeSheetAttributes from "../../modifiers/merge-sheet-attributes.js";
import outletAnimationModifier from "./outlet-animation-modifier.js";
import registerSheetElement from "./register-sheet-element.js";

const DSheetTitle = <template>
  <h2
    class="d-sheet__title"
    id={{@sheet.titleId}}
    ...attributes
    {{registerSheetElement @sheet.registerTitle @sheet.unregisterTitle}}
    {{outletAnimationModifier @sheet @travelAnimation @stackingAnimation}}
    {{mergeSheetAttributes
      "outlet"
      "title"
      (if @sheet.isStackAnimating "animating")
    }}
  >
    {{yield}}
  </h2>
</template>;

export default DSheetTitle;
