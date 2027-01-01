import type { TemplateOnlyComponent } from "@ember/component/template-only";
import { modifier } from "ember-modifier";
import mergeSheetAttributes from "../../modifiers/merge-sheet-attributes.ts";
import Outlet from "./outlet.gts";
import type { OutletArgs } from "./types.ts";

const syncPresence = modifier(
  (_element: HTMLDivElement, [setPresence]: [(present: boolean) => void]) => {
    setPresence(true);

    return () => setPresence(false);
  }
);

const BleedingBackground: TemplateOnlyComponent<{
  Element: HTMLDivElement;
  Args: OutletArgs;
  Blocks: { default: [] };
}> = <template>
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
