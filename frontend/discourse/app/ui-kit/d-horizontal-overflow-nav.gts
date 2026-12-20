import Component from "@glimmer/component";
import { modifier } from "ember-modifier";
import DOverflowControls, {
  type DOverflowControlsBag,
} from "discourse/ui-kit/d-overflow-controls";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";

const ACTIVE_ITEM = "a.active, button.active";

const EDGE_CLASSES = {
  left: "horizontal-overflow-nav__scroll-left",
  right: "horizontal-overflow-nav__scroll-right",
};

interface DHorizontalOverflowNavSignature {
  Args: {
    /** The accessible name of the navigation landmark, already translated. */
    ariaLabel?: string;

    /** Extra class(es) added to the list element. */
    className?: string;
  };

  /** The list element. Consumers yield its `li` children. */
  Element: HTMLUListElement;

  Blocks: {
    /** The `li` items of the list. */
    default: [];
  };
}

/**
 * A navigation bar whose pills scroll sideways when they outgrow it, built
 * on `DOverflowControls`: edge fades, chevrons, press-and-hold, and the
 * active item revealed on mount.
 *
 * Consumers yield bare `li` elements. The list keeps the `nav-pills`
 * styling contract and receives every attribute.
 */
export default class DHorizontalOverflowNav extends Component<DHorizontalOverflowNavSignature> {
  /**
   * Reveals the active item, centered in the strip on mount. When no active
   * item exists on mount, as in a portal-filled list, it reveals the first
   * one that appears. A nav that stays mounted while its items change (the
   * same header across pages) brings each new active item into view.
   */
  revealActive = modifier(
    (list: HTMLElement, [strip]: [strip: DOverflowControlsBag]) => {
      let revealed: HTMLElement | null = null;

      const reveal = () => {
        const active = list.querySelector<HTMLElement>(ACTIVE_ITEM);
        if (!active || active === revealed) {
          return;
        }
        strip.reveal(active, { align: revealed ? "nearest" : "center" });
        revealed = active;
      };

      reveal();

      const observer = new MutationObserver(reveal);
      observer.observe(list, {
        attributeFilter: ["class"],
        childList: true,
        subtree: true,
      });

      return () => observer.disconnect();
    }
  );

  <template>
    <nav aria-label={{@ariaLabel}} class="horizontal-overflow-nav">
      <DOverflowControls
        @axis="horizontal"
        @edgeButtonClasses={{EDGE_CLASSES}}
        @ownedScroller={{true}}
        @wrapperClass="horizontal-overflow-nav__controls"
        as |strip|
      >
        <ul
          class={{dConcatClass "nav-pills action-list" @className}}
          ...attributes
          {{strip.scroller}}
          {{this.revealActive strip}}
        >
          {{yield}}
        </ul>
      </DOverflowControls>
    </nav>
  </template>
}
