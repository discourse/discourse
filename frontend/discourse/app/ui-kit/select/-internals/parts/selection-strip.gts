import Component from "@glimmer/component";
import { concat } from "@ember/helper";
import { action } from "@ember/object";
import { guidFor } from "@ember/object/internals";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import willDestroy from "@ember/render-modifiers/modifiers/will-destroy";
import { cancel, schedule } from "@ember/runloop";
import { service } from "@ember/service";
import { modifier as createModifier } from "ember-modifier";
import { makeArray } from "discourse/lib/helpers";
import type { CapabilitiesService } from "discourse/services/capabilities";
import DAsyncContent from "discourse/ui-kit/d-async-content";
import DSkeleton from "discourse/ui-kit/d-skeleton";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import dOnResize from "discourse/ui-kit/modifiers/d-on-resize";
import dRovingFocus, {
  type DRovingFocusApi,
} from "discourse/ui-kit/modifiers/d-roving-focus";
import AnimatedPresence, {
  exited,
  type PresenceEntry,
} from "discourse/ui-kit/select/-internals/animated-presence";
import HeldValue from "discourse/ui-kit/select/-internals/parts/held-value";
import SelectEngine, {
  type SelectHeldRow,
  type SelectLoadRequest,
  type SelectResolvedOption,
  type SelectValue,
} from "discourse/ui-kit/select/select-engine";

interface SelectionStripSignature {
  /** The component's arguments. */
  Args: {
    /** The headless selection engine. */
    engine: SelectEngine;
    /** The current controlled selection, in held order. */
    value?: SelectValue;
    /** Resolves labels through the same cache as the trigger. */
    resolveSelection: (
      value: unknown,
      request?: SelectLoadRequest
    ) =>
      | readonly SelectHeldRow[]
      | Promise<readonly SelectHeldRow[] | undefined>
      | undefined;
    /** Whether mutation is disabled. */
    locked: boolean;
    /** Whether the consumer supplies selected-item markup. */
    hasSelectionBlock: boolean;
    /** Whether the consumer supplies unresolved-item markup. */
    hasUnresolvedBlock: boolean;
    /** Registers this strip's independent roving group. */
    onRegisterRoving: (api: DRovingFocusApi | null) => void;
    /** Focuses a remaining chip by index. */
    focusStrip: (index: number) => boolean;
    /** Focuses the query or list when no chip remains. */
    focusFallback: () => void;
    /** Returns desktop typeahead navigation from the strip to its query input. */
    returnToInput?: () => void;
    /** Remeasures the results when the strip's height changes. */
    onResize: () => void;
  };
  /** The call site's blocks, passed through. */
  Blocks: {
    /** Consumer markup for a resolved held item. */
    selection?: [
      /** The held option, as the select resolved it. */ option: SelectResolvedOption,
    ];
    /** Consumer markup for an unavailable held item. */
    unresolved?: [
      /** The held option the select could not resolve. */ option: SelectResolvedOption,
    ];
  };
}

/** Scrolls `container` by the least amount that brings `item` fully into view. */
function scrollWithin(container: HTMLElement, item: Element): void {
  const box = container.getBoundingClientRect();
  const rect = item.getBoundingClientRect();
  // Rects follow any transform on an ancestor; scrollTop is in the container's own pixels.
  const scale = box.height / container.offsetHeight || 1;
  if (rect.bottom > box.bottom) {
    container.scrollTop += (rect.bottom - box.bottom) / scale;
  } else if (rect.top < box.top) {
    container.scrollTop -= (box.top - rect.top) / scale;
  }
}

/** Removable held items in an overlay, with its own scroll and roving focus. */
export default class SelectionStrip extends Component<SelectionStripSignature> {
  /** The device capabilities service. */
  @service declare capabilities: CapabilitiesService;

  /**
   * Placeholders show while the held labels load, and items that go meanwhile must not come
   * back only to exit.
   */
  resetPresence = createModifier(() => {
    this.#presence.reset();
  });

  /**
   * Scrolls a chip added since the last render into the strip's view, so a pick is seen. Its
   * entries are the strip's items one for one, exiting ones included.
   */
  revealAdded = createModifier<{
    Element: HTMLElement;
    Args: { Positional: [entries: readonly PresenceEntry<SelectHeldRow>[]] };
  }>((element, [entries]) => {
    const previous = this.#keys;
    const held = entries.filter((entry) => !entry.exiting);
    this.#keys = new Set(held.map((entry) => entry.key));
    const index = previous
      ? entries.findLastIndex(
          (entry) => !entry.exiting && !previous.has(entry.key)
        )
      : -1;
    if (index < 0) {
      return;
    }
    const reveal = schedule("afterRender", () => {
      const item = element.children[index];
      if (item) {
        scrollWithin(element, item);
      }
    });
    return () => cancel(reveal);
  });

  /** The held keys last rendered, to tell a new chip from one already shown. */
  #keys: Set<unknown> | null = null;
  #presence = new AnimatedPresence<SelectHeldRow>();

  /** Stable prefix for label and removal-hint associations. */
  get idPrefix(): string {
    return `d-select-strip-${guidFor(this)}`;
  }

  /** One inert placeholder per held value while labels resolve. */
  get skeletons(): number[] {
    return makeArray(this.args.value).map((_, index) => index);
  }

  /**
   * The held items, plus removed ones kept on screen while they exit.
   *
   * @param chips - The held items.
   * @returns The items to render, in order.
   */
  @action
  stripEntries(
    chips: readonly SelectHeldRow[] | undefined
  ): PresenceEntry<SelectHeldRow>[] {
    return this.#presence.withExits(chips);
  }

  /** Pressing the strip's own background or scrollbar leaves typing in the query input. */
  @action
  keepQueryFocus(event: FocusEvent): void {
    if (event.target === event.currentTarget) {
      this.args.returnToInput?.();
    }
  }

  /** Preserves query focus on pointer presses, including synthesized mouse events. */
  @action
  preventPointerBlur(event: Event): void {
    event.preventDefault();
  }

  /** Handles removal keys before the roving group's activation handler. */
  @action
  handleKeydown(
    chip: SelectHeldRow,
    index: number,
    event: KeyboardEvent
  ): void {
    if (event.isComposing) {
      return;
    }
    if (
      this.args.returnToInput &&
      (event.key === "ArrowUp" ||
        event.key === "ArrowDown" ||
        (event.key === "Tab" && event.shiftKey))
    ) {
      event.preventDefault();
      event.stopPropagation();
      this.args.returnToInput();
      return;
    }
    if (["Enter", " ", "Backspace", "Delete"].includes(event.key)) {
      event.preventDefault();
      event.stopPropagation();
      this.#remove(chip, index, true);
    }
  }

  /** Pointer activation preserves focus; assistive activation restores a neighbor. */
  @action
  removeSelected(chip: SelectHeldRow, index: number, event: MouseEvent): void {
    event.stopPropagation();
    this.#remove(chip, index, document.activeElement === event.currentTarget);
  }

  /** Converts a held item's id to its attribute value. */
  chipValue(chip: SelectHeldRow): string {
    return String(chip.value ?? "");
  }

  /**
   * The ids naming a remove button: its item's label, then its hint, which says how to remove
   * it or why it can't be removed. On touch an unlocked item is named by a plain "Remove X"
   * label instead, so it gets none.
   *
   * @param index - The item's position.
   * @param locked - Whether the item is locked.
   * @returns The ids, or `undefined` for an unlocked item on touch.
   */
  @action
  removeLabelledBy(index: number, locked: boolean): string | undefined {
    if (!locked && this.capabilities.touch) {
      return undefined;
    }
    return `${this.idPrefix}-${index}-label ${this.idPrefix}-${index}-hint`;
  }

  /** Whether a held item is locked, read live because its descriptor is resolved once. */
  @action
  isLockedChip(chip: SelectHeldRow): boolean {
    return this.args.engine.isLockedValue(chip.value);
  }

  #remove(chip: SelectHeldRow, index: number, restoreFocus: boolean): void {
    if (this.args.locked || this.isLockedChip(chip)) {
      return;
    }
    // Move focus before the chip unmounts, so it never falls through to the page. The
    // neighbour before it keeps its place; the first chip hands focus to the one after it.
    if (restoreFocus) {
      const isLast = makeArray(this.args.value).length === 1;
      if (isLast || !this.args.focusStrip(index > 0 ? index - 1 : 1)) {
        this.args.focusFallback();
      }
    }
    this.args.engine.deselect(chip.record);
  }

  <template>
    <DAsyncContent @asyncData={{@resolveSelection}} @context={{@value}}>
      <:loading>
        <ul
          aria-label={{@engine.text "stripLabel"}}
          class="d-select__strip"
          role="list"
          tabindex="-1"
          {{dOnResize @onResize}}
          {{didInsert @onResize}}
          {{willDestroy @onResize}}
          {{this.resetPresence}}
          {{on "focusin" this.keepQueryFocus}}
        >
          {{#each this.skeletons as |index|}}
            <li class="d-select__strip-item" data-key={{index}}>
              <DSkeleton @variant="text" />
            </li>
          {{/each}}
        </ul>
      </:loading>
      <:content as |chips|>
        {{#let (this.stripEntries chips) as |entries|}}
          <ul
            aria-label={{@engine.text "stripLabel"}}
            class="d-select__strip"
            role="list"
            tabindex="-1"
            {{dOnResize @onResize}}
            {{didInsert @onResize}}
            {{willDestroy @onResize}}
            {{dRovingFocus
              itemSelector=".d-select__strip-remove"
              disabledItems="focusable"
              itemsKey=chips
              orientation="horizontal"
              restoreLostFocus=false
              onRegisterApi=@onRegisterRoving
            }}
            {{this.revealAdded entries}}
            {{on "focusin" this.keepQueryFocus}}
          >
            {{#each entries key="key" as |entry|}}
              {{#let
                entry.item entry.index (this.isLockedChip entry.item)
                as |chip index locked|
              }}
                {{! An exiting item is only a picture of one, out of reach until its exit ends. }}
                <li
                  aria-hidden={{if entry.exiting "true"}}
                  class="d-select__strip-item
                    {{if locked '--locked'}}
                    {{if entry.exiting '--exiting'}}"
                  data-name={{@engine.getSelectionLabel chip.record}}
                  data-value={{this.chipValue chip}}
                  inert={{entry.exiting}}
                  {{exited entry.done}}
                >
                  <button
                    {{! A locked item stays focusable so its name says why it can't be removed. }}
                    aria-disabled={{if locked "true"}}
                    aria-label={{if
                      (and this.capabilities.touch (not locked))
                      (@engine.text
                        "removeSelected"
                        (hash item=(@engine.getSelectionLabel chip.record))
                      )
                    }}
                    aria-labelledby={{unless
                      entry.exiting
                      (this.removeLabelledBy index locked)
                    }}
                    class="d-select__strip-remove"
                    disabled={{@locked}}
                    tabindex="-1"
                    type="button"
                    {{! eslint-disable-next-line ember/template-no-pointer-down-event-binding }}
                    {{on "pointerdown" this.preventPointerBlur}}
                    {{! eslint-disable-next-line ember/template-no-pointer-down-event-binding }}
                    {{on "mousedown" this.preventPointerBlur}}
                    {{on "click" (fn this.removeSelected chip index)}}
                    {{on "keydown" (fn this.handleKeydown chip index)}}
                  >
                    <span
                      aria-hidden="true"
                      class="d-select__strip-label"
                      id={{unless
                        entry.exiting
                        (concat this.idPrefix "-" index "-label")
                      }}
                    >
                      <HeldValue
                        @engine={{@engine}}
                        @icon={{true}}
                        @record={{chip.record}}
                        @selectionBlock={{@hasSelectionBlock}}
                        @unresolvedBlock={{@hasUnresolvedBlock}}
                      >
                        <:selection as |option|>
                          {{~yield option to="selection"~}}
                        </:selection>
                        <:unresolved as |option|>
                          {{~yield option to="unresolved"~}}
                        </:unresolved>
                      </HeldValue>
                    </span>
                    <span
                      class="sr-only"
                      id={{unless
                        entry.exiting
                        (concat this.idPrefix "-" index "-hint")
                      }}
                    >
                      {{~#if locked~}}
                        {{~@engine.text
                          "lockedHint"
                          (hash item=(@engine.getSelectionLabel chip.record))
                        ~}}
                      {{~else~}}
                        {{~@engine.text "removeHint"~}}
                      {{~/if~}}
                    </span>
                    {{dIcon (if locked "lock" "xmark")}}
                  </button>
                </li>
              {{/let}}
            {{/each}}
          </ul>
        {{/let}}
      </:content>
    </DAsyncContent>
  </template>
}
