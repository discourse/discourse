import mergeSheetAttributes from "../../modifiers/merge-sheet-attributes.js";
import outletAnimationModifier from "./outlet-animation-modifier.js";
import registerSheetElement from "./register-sheet-element.js";

const ContentTag = <template>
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
