import type { TemplateOnlyComponent } from "@ember/component/template-only";
import mergeSheetAttributes from "../../modifiers/merge-sheet-attributes.ts";
import outletAnimationModifier from "./outlet-animation-modifier.ts";
import type { OutletArgs } from "./types.ts";

const Outlet: TemplateOnlyComponent<{
  Element: HTMLDivElement;
  Args: OutletArgs;
  Blocks: { default: [] };
}> = <template>
  <div
    ...attributes
    {{outletAnimationModifier @sheet @travelAnimation @stackingAnimation}}
    {{mergeSheetAttributes "outlet" (if @sheet.isStackAnimating "animating")}}
  >
    {{yield}}
  </div>
</template>;

export default Outlet;
