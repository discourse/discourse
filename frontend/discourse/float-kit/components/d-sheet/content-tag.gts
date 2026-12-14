import type { TemplateOnlyComponent } from "@ember/component/template-only";
import mergeSheetAttributes from "../../modifiers/merge-sheet-attributes.js";
import outletAnimationModifier from "./outlet-animation-modifier.ts";
import registerSheetElement from "./register-sheet-element.js";
import type { OutletArgs } from "./types.ts";

const ContentTag: TemplateOnlyComponent<{
  Element: HTMLDivElement;
  Args: OutletArgs;
  Blocks: { default: [] };
}> = <template>
  <div
    ...attributes
    {{mergeSheetAttributes
      "content"
      @sheet.contentPlacementAttribute
      @sheet.tracks
      (if @sheet.scrollContainerShouldBePassThrough "no-pointer-events")
      (if @sheet.bleedingBackgroundPresent "bleeding-background-present")
    }}
    {{registerSheetElement @sheet.registerContent @sheet.unregisterContent}}
    {{outletAnimationModifier @sheet @travelAnimation @stackingAnimation}}
  >
    {{yield}}
  </div>
</template>;

export default ContentTag;
