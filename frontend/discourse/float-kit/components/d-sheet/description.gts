import type { TemplateOnlyComponent } from "@ember/component/template-only";
import mergeSheetAttributes from "../../modifiers/merge-sheet-attributes.js";
import outletAnimationModifier from "./outlet-animation-modifier.ts";
import registerSheetElement from "./register-sheet-element.js";
import type { OutletArgs } from "./types.ts";

const DSheetDescription: TemplateOnlyComponent<{
  Element: HTMLParagraphElement;
  Args: OutletArgs;
  Blocks: { default: [] };
}> = <template>
  <p
    class="d-sheet__description"
    id={{@sheet.descriptionId}}
    ...attributes
    {{registerSheetElement
      @sheet.registerDescription
      @sheet.unregisterDescription
    }}
    {{outletAnimationModifier @sheet @travelAnimation @stackingAnimation}}
    {{mergeSheetAttributes
      "outlet"
      "description"
      (if @sheet.isStackAnimating "animating")
    }}
  >
    {{yield}}
  </p>
</template>;

export default DSheetDescription;
