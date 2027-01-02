import type { TOC } from "@ember/component/template-only";
import DButton from "discourse/ui-kit/d-button";
import { i18n } from "discourse-i18n";

interface DCollapseToggleSignature {
  Args: {
    /** Whether the region is collapsed. */
    collapsed: boolean;

    /** The ID of the region the button shows and hides. */
    controls: string;

    /** The name of the region, already translated, for the accessible name. */
    label: string;

    /** Called when the button is pressed. */
    onToggle: () => void;
  };
  Element: HTMLButtonElement | HTMLAnchorElement;
}

/**
 * The disclosure button for one collapsible region of a list, such as a
 * section of an editor. The caller owns the collapsed state and hides the
 * region it names in `@controls`.
 */
const DCollapseToggle: TOC<DCollapseToggleSignature> = <template>
  <DButton
    class="btn-flat btn-small d-collapse-toggle"
    ...attributes
    @action={{@onToggle}}
    @ariaControls={{@controls}}
    @ariaExpanded={{if @collapsed false true}}
    @icon={{if @collapsed "angle-right" "angle-down"}}
    @translatedAriaLabel={{if
      @collapsed
      (i18n "collapse_toggle.expand" name=@label)
      (i18n "collapse_toggle.collapse" name=@label)
    }}
  />
</template>;

export default DCollapseToggle;
