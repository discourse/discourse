import mergeSheetAttributes from "../../modifiers/merge-sheet-attributes.js";
import outletAnimationModifier from "./outlet-animation-modifier.js";

const Outlet = <template>
  <div
    ...attributes
    {{outletAnimationModifier @sheet @travelAnimation @stackingAnimation}}
    {{mergeSheetAttributes "outlet" (if @sheet.isStackAnimating "animating")}}
  >
    {{yield}}
  </div>
</template>;

export default Outlet;
