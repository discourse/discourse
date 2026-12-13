import { modifier } from "ember-modifier";
import mergeSheetAttributes from "../../modifiers/merge-sheet-attributes.js";
import Outlet from "./outlet.gjs";

const syncPresence = modifier((_element, [setPresence]) => {
  setPresence(true);

  return () => setPresence(false);
});

const BleedingBackground = <template>
  <Outlet
    ...attributes
    @sheet={{@sheet}}
    @stackingAnimation={{@stackingAnimation}}
    @travelAnimation={{@travelAnimation}}
    {{syncPresence @sheet.setBleedingBackgroundPresent}}
    {{mergeSheetAttributes
      "bleeding-background"
      @sheet.contentPlacementAttribute
      @sheet.tracks
      @sheet.stagingAttribute
      (if @sheet.isCenteredTrack "bleed-disabled")
    }}
  >
    {{yield}}
  </Outlet>
</template>;

export default BleedingBackground;
