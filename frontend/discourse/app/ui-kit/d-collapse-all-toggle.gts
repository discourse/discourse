import type { TOC } from "@ember/component/template-only";
import DButton from "discourse/ui-kit/d-button";

interface DCollapseAllToggleSignature {
  Args: {
    /** Whether every region is expanded; if any is collapsed, the button expands all. */
    expanded: boolean;

    /** Called when the button is pressed. */
    onToggle: () => void;

    /** Disables the button, e.g. when there is nothing to toggle. */
    disabled?: boolean;
  };
  Element: HTMLButtonElement | HTMLAnchorElement;
}

/**
 * Collapses or expands every collapsible region of a list at once, like the
 * sidebar's control for its sections.
 */
const DCollapseAllToggle: TOC<DCollapseAllToggleSignature> = <template>
  <DButton
    class="btn-default d-collapse-all-toggle"
    ...attributes
    @action={{@onToggle}}
    @disabled={{@disabled}}
    @icon={{if @expanded "angles-up" "angles-down"}}
    @title={{if
      @expanded
      "sidebar.collapse_all_sections"
      "sidebar.expand_all_sections"
    }}
  />
</template>;

export default DCollapseAllToggle;
