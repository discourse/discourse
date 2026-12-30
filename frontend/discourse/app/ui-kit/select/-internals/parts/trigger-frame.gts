import Helper from "@ember/component/helper";
import type { TemplateOnlyComponent } from "@ember/component/template-only";
import dIcon from "discourse/ui-kit/helpers/d-icon";

type IconMarkup = ReturnType<typeof dIcon>;

interface CaretMarkupSignature {
  Args: { Positional: [caret: string, turn: string | undefined] };
  Return: IconMarkup;
}

/**
 * Draws the caret, and reuses its last markup while the glyph and turn stay the same.
 *
 * The engine recomputes the caret on every value change, because extensions may base it on
 * the value. Glimmer replaces trusted markup whenever it gets a new object, even an identical
 * one, and a new element would replay the stylesheet's entrance.
 */
class CaretMarkup extends Helper<CaretMarkupSignature> {
  #caret?: string;
  #markup?: IconMarkup;
  #turn?: string;

  compute([
    caret,
    turn,
  ]: CaretMarkupSignature["Args"]["Positional"]): IconMarkup {
    if (!this.#markup || caret !== this.#caret || turn !== this.#turn) {
      this.#caret = caret;
      this.#turn = turn;
      this.#markup = dIcon(caret, {
        class: `d-select__caret ${turn ?? ""}`.trim(),
      });
    }
    return this.#markup;
  }
}

interface TriggerFrameSignature {
  /** The component's arguments. */
  Args: {
    /** Whether asynchronous selection work is pending. */
    pending: boolean;
    /** The leading (decorative) trigger icon, or `undefined` for none. */
    icon?: string;
    /** The caption drawn before the variant's middle, which names the control. */
    caption?: string;
    /** The caption's id, which `aria-labelledby` can name. */
    captionId: string;
    /** Whether the caption names the control, so it is left out of the trigger's value. */
    captionIsName?: boolean;
    /** The already-resolved caret icon (open/closed is decided by the parent). */
    caret: string;
    /** The caret's turn modifier, which turns it while the list is open. */
    caretTurn?: string;
    /** Whether to render the caret (the parent defaults this to `true`). */
    showCaret?: boolean;
    /**
     * Whether to render the clear control (parent gates this on value + `clearMode` "button" + not
     * locked).
     */
    showClear?: boolean;
    /** The clear control's accessible name. */
    clearLabel?: string;
    /** Clears the whole selection; stops the click from toggling the overlay. */
    onClear: (event: MouseEvent) => void;
    /** Focuses the control when a wrapping label forwards its activation to the sink. */
    onLabelActivate: (event: MouseEvent) => void;
  };
  /** The call site's blocks, passed through. */
  Blocks: {
    /**
     * The variant-specific trigger middle — the multi chips + query input, the single
     * typeahead presentation + input, or the button/static value.
     */
    default: [];
  };
}

/**
 * Absorbs the click a wrapping label forwards into a trigger. It must come first in the trigger,
 * before any remove or clear button a label would otherwise activate.
 */
export const LabelSink: TemplateOnlyComponent<{
  Args: { onActivate: (event: MouseEvent) => void };
}> = <template>
  {{! Must stay first: a wrapping label activates its first labelable descendant, which would
    otherwise be a remove or clear button. display is inline because the trigger is a flex row
    with a gap. }}
  <input
    class="d-select__label-sink"
    hidden
    style="display: none"
    type="text"
    {{on "click" @onActivate}}
  />
</template>;

/**
 * The frame shared by every trigger variant, rendered as siblings with no wrapper. Keep
 * `{{yield}}` outside any conditional: re-inserting the input loses focus and its roving
 * controller.
 */
const TriggerFrame: TemplateOnlyComponent<TriggerFrameSignature> = <template>
  <LabelSink @onActivate={{@onLabelActivate}} />
  {{#if @icon}}
    {{dIcon @icon class="d-select__leading-icon"}}
  {{/if}}
  {{#if @caption}}
    {{! A static trigger's contents are read as its value, after its name. The caption that
      names it is hidden from that reading and still names it, since a name is read from
      the elements it refers to even when they are hidden. }}
    <span
      aria-hidden={{if @captionIsName "true"}}
      class="d-select__caption"
      id={{@captionId}}
    >{{@caption}}</span>
  {{/if}}
  {{yield}}
  {{#if @showClear}}
    <button
      aria-label={{@clearLabel}}
      class="d-select__clear"
      {{! Not a tab stop: a pointer affordance only. Keyboard users clear via Backspace/Delete,
        handled by the parent on the input / control trigger. }}
      tabindex="-1"
      type="button"
      {{on "click" @onClear}}
    >
      {{dIcon "xmark"}}
    </button>
  {{/if}}
  {{#if @pending}}
    {{dIcon "spinner" class="d-select__pending-icon"}}
  {{else if @showCaret}}
    {{CaretMarkup @caret @caretTurn}}
  {{/if}}
</template>;

export default TriggerFrame;
