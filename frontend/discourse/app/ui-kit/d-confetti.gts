import type { TOC } from "@ember/component/template-only";
import { prefersReducedMotion } from "discourse/lib/utilities";

/** The stylesheet sets one trajectory per particle, up to this many. */
const PARTICLES = Array.from({ length: 50 }, (_, index) => index);

interface DConfettiSignature {
  Element: HTMLDivElement;
}

/**
 * A single burst of confetti, to mark something the user just achieved. Render it at the moment
 * of the achievement; the burst plays once and leaves nothing visible behind.
 *
 * The burst spreads from the centre of the nearest positioned ancestor and is purely decorative:
 * it is hidden from assistive technology, takes no pointer events, and renders nothing for users
 * who asked for reduced motion. Position it with a class of your own.
 */
const DConfetti: TOC<DConfettiSignature> = <template>
  {{#unless (prefersReducedMotion)}}
    <div aria-hidden="true" class="d-confetti" ...attributes>
      {{#each PARTICLES}}
        <span class="d-confetti__particle"></span>
      {{/each}}
    </div>
  {{/unless}}
</template>;

export default DConfetti;
