import type { TemplateOnlyComponent } from "@ember/component/template-only";
import mergeSheetAttributes from "../../modifiers/merge-sheet-attributes.ts";
import outletAnimationModifier from "./outlet-animation-modifier.ts";
import registerSheetElement from "./register-sheet-element.ts";
import type { OutletArgs } from "./types.ts";

const DSheetTitle: TemplateOnlyComponent<{
  Element: HTMLHeadingElement;
  Args: OutletArgs;
  Blocks: { default: [] };
}> = <template>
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
