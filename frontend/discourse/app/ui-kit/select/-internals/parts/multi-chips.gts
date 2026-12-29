import Component from "@glimmer/component";
import { concat } from "@ember/helper";
import { action } from "@ember/object";
import { guidFor } from "@ember/object/internals";
import { cancel, schedule } from "@ember/runloop";
import { service } from "@ember/service";
import type { TrackedAsyncData } from "ember-async-data";
import { modifier as createModifier } from "ember-modifier";
import { makeArray } from "discourse/lib/helpers";
import type { CapabilitiesService } from "discourse/services/capabilities";
import DAsyncContent from "discourse/ui-kit/d-async-content";
import DSkeleton from "discourse/ui-kit/d-skeleton";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import dOnResize from "discourse/ui-kit/modifiers/d-on-resize";
import dRovingFocus, {
  type DRovingFocusApi,
  type DRovingFocusAxis,
} from "discourse/ui-kit/modifiers/d-roving-focus";
import AnimatedPresence, {
  exited,
  type PresenceEntry,
} from "discourse/ui-kit/select/-internals/animated-presence";
import type SelectPresenterBase from "discourse/ui-kit/select/-internals/coordinators/select-presenter-base";
import keepAboveKeyboard from "discourse/ui-kit/select/-internals/modifiers/keep-above-keyboard";
import ComboboxQueryInput from "discourse/ui-kit/select/-internals/parts/combobox-query-input";
import HeldValue from "discourse/ui-kit/select/-internals/parts/held-value";
import { LabelSink } from "discourse/ui-kit/select/-internals/parts/trigger-frame";
import SelectEngine, {
  type SelectHeldRow,
  type SelectResolvedOption,
  type SelectValue,
} from "discourse/ui-kit/select/select-engine";

interface MultiChipsSignature {
  /** The component's arguments. */
  Args: {
    /** Whether asynchronous selection work is pending. */
    pending: boolean;
    /** The current bound selection. */
    value?: SelectValue;
    /** The headless selection engine. */
    engine: SelectEngine;
    /** The component's presenter. */
    presenter: Pick<SelectPresenterBase, "isLocked" | "isDisabled"> & {
      maxVisibleChips?: number;
    };
    /**
     * Whether the chips sit in a search field above a shown list, a panel's or a list's, rather
     * than in the trigger. Such a field shows every held chip and lets Tab reach the panel host.
     */
    searchField?: boolean;
    /** Remeasures the list when this field wraps or changes height. */
    onResize?: () => void;
    /** Drops virtual list focus when a chip takes DOM focus. */
    onChipFocus?: () => void;
    /** Whether the field contains a query input. */
    fieldRendersInput: boolean;
    /** Whether the chips rove and offer removal. */
    triggerChipsInteractive: boolean;
    /** Whether the input claims the listbox through aria-owns. */
    ariaOwns: boolean;
    /** Whether an open panel that lists the held items replaces the chips with a count. */
    summarizeWhileExpanded?: boolean;
    /** Overrides Escape's close action. Defaults to closeMenu. */
    onEscape?: (event: KeyboardEvent) => void;
    /**
     * `"editing"` (the default) shows the query only while editing. `"always"` always shows the
     * engine's filter.
     */
    queryDisplay?: "editing" | "always";
    /** The input's accessible name. */
    label?: string;
    /** Ids of the elements naming the input, used instead of `label`. */
    labelledBy?: string;
    /** The field placeholder. */
    placeholder?: string;
    /** A decorative trailing icon, shown only when the field is a search field. */
    searchIcon?: string;
    /** The id of the currently rendered listbox. */
    listboxId?: string;
    /** Whether the menu is expanded. */
    expanded: boolean;
    /** Whether query editing has begun. */
    editing: boolean;
    /** The combobox element id. */
    id?: string;
    /** Whether the combobox is invalid. */
    invalid?: boolean;
    /** External description ids for the combobox. */
    describedBy?: string;
    /** Whether the consumer supplied custom selection markup. */
    hasSelectionBlock: boolean;
    /** Whether the consumer supplied custom markup for a selection that is still resolving. */
    hasSelectionLoadingBlock: boolean;
    /** Whether the consumer supplied custom markup for a held value that cannot be resolved. */
    hasUnresolvedBlock: boolean;
    /**
     * The held values' chip descriptors, resolved once by the host and shared with its description.
     */
    selection: TrackedAsyncData<readonly SelectHeldRow[] | undefined>;
    /** Opens the menu. */
    showMenu: () => void;
    /** Closes the menu. */
    closeMenu: () => void;
    /** Focuses the query input. */
    focusInput: () => void;
    /** Moves focus to a chip by index. */
    focusChip: (index: number) => boolean;
    /** Reports the chip roving-focus API to the owner. */
    onRegisterChipRoving: (api: DRovingFocusApi | null) => void;
    /** Determines whether focus should select the displayed label. */
    shouldSelectOnFocus?: () => boolean;
    /** Handles query editing. */
    onEdit?: () => void;
    /** Handles parsed pastes on the query input. */
    onPaste: (event: ClipboardEvent) => void | Promise<void>;
    /** Captures the query input. */
    registerInput: (element: HTMLInputElement) => void;
    /** Handles focus leaving the query input. */
    onBlur?: (event: FocusEvent) => void;
    /** Handles selection-removal keys on the query input. */
    onInputKeydown: (event: KeyboardEvent) => void;
    /** Whether the keyboard-occlusion correction should run. */
    shouldCorrectKeyboardOcclusion?: () => boolean;
  };
  /** The call site's blocks, passed through. */
  Blocks: {
    /** Custom markup for a selected record. */
    selection?: [
      /** The held option, as the select resolved it. */
      option: SelectResolvedOption,
    ];
    /** Custom markup shown in place of a selection while it resolves. */
    selectionLoading?: [];
    /** Custom markup for a held value that cannot be resolved. */
    unresolved?: [
      /** The held option the select could not resolve. */
      option: SelectResolvedOption,
    ];
  };
}

/** A multi-select's held values as removable chips, followed by the query input. */
export default class MultiChips extends Component<MultiChipsSignature> {
  /** The device capabilities service. */
  @service declare capabilities: CapabilitiesService;

  /** Records the placeholder the input was last rendered with, for `inputPlaceholder`. */
  notePlaceholder = createModifier<{
    Element: HTMLElement;
    Args: { Positional: [placeholder: string | undefined] };
  }>((_element, [placeholder]) => {
    this.#shownPlaceholder = placeholder;
  });

  /**
   * Placeholders show while the held labels load, and chips that go meanwhile must not come
   * back only to exit.
   */
  resetPresence = createModifier(() => {
    this.#presence.reset();
  });

  /**
   * Keeps the focused chip or caret line in view. Its positionals, the held values and their
   * resolved labels, only make it re-run when either changes.
   */
  watchField = createModifier<{
    Element: HTMLElement;
    Args: { Positional: [value: unknown, resolved: unknown] };
    // Reading the positionals is what makes the modifier re-run when they change.
    // eslint-disable-next-line @typescript-eslint/no-unused-vars
  }>((element, [_value, _resolved]) => {
    this.#element = element;
    const check = schedule("afterRender", () => {
      if (!this.isDestroying && element.contains(document.activeElement)) {
        this.#revealFocused();
      }
    });
    return () => {
      cancel(check);
    };
  });

  #element: HTMLElement | null = null;
  #presence = new AnimatedPresence<SelectHeldRow>();
  #shownPlaceholder: string | undefined;

  /**
   * The query input's placeholder. While a removed chip exits it keeps taking its room, so a
   * prompt that comes back with the removal waits for the exit to end rather than wrapping the
   * input onto a row of its own for a moment.
   */
  get inputPlaceholder(): string | undefined {
    const selection = this.args.selection;
    if (selection.isResolved && this.#presence.exiting(selection.value ?? [])) {
      return this.#shownPlaceholder;
    }
    return this.args.pending
      ? this.args.engine.text("updatingSelection")
      : this.args.placeholder;
  }

  /** Whether the chips are hidden behind a count while the overlay is open. */
  get summarized(): boolean {
    return Boolean(
      this.args.summarizeWhileExpanded &&
      this.args.expanded &&
      this.args.engine.hasValue
    );
  }

  /** The count shown in place of the chips. */
  get summary(): string {
    return this.args.engine.text("selectedCount", {
      count: makeArray(this.args.engine.value).length,
    });
  }

  /** Stable prefix for the per-chip element ids (label + remove button). */
  get chipIdPrefix(): string {
    return `d-select-chip-${guidFor(this)}`;
  }

  /** Stable id for the query input's `aria-describedby` chip-navigation hint. */
  get chipHintId(): string {
    return `d-select-chip-hint-${guidFor(this)}`;
  }

  /**
   * Mirrors held chips, with one placeholder for an update on an empty selection.
   */
  get chipSkeletons(): Array<{ key: number }> {
    const count = Math.max(
      this.args.pending ? 1 : 0,
      makeArray(this.args.value).length
    );
    return Array.from({ length: count }, (_, key) => ({ key }));
  }

  /** The decorative count of held values beyond the visible chips. */
  get moreLabel(): string | undefined {
    const maximum = this.args.searchField
      ? undefined
      : this.args.presenter.maxVisibleChips;
    const count = makeArray(this.args.engine.value).length;
    if (maximum === undefined || count <= maximum) {
      return undefined;
    }
    return maximum === 0
      ? this.args.engine.text("compactCount", { count })
      : this.args.engine.text("moreChips", { count: count - maximum });
  }

  /** Says the field is required on the trigger's input only: a search field filters the list. */
  get ariaRequired(): "true" | undefined {
    return !this.args.searchField && this.args.engine.ariaRequired
      ? "true"
      : undefined;
  }

  /** Display-only chips describe the panel instead of advertising trigger-chip removal. */
  get chipHint(): string | undefined {
    if (!this.args.engine.hasValue) {
      return undefined;
    }
    if (!this.args.triggerChipsInteractive) {
      return this.args.engine.text("selectedOptionsHint");
    }
    return this.args.engine.text("chipsHint", {
      rtl: document.documentElement.classList.contains("rtl"),
    });
  }

  /** Restricts both resolved chips and loading placeholders to the trigger budget. */
  @action
  visibleChips<T>(chips: readonly T[] | undefined): readonly T[] {
    return this.args.searchField ||
      this.args.presenter.maxVisibleChips === undefined
      ? (chips ?? [])
      : (chips ?? []).slice(0, this.args.presenter.maxVisibleChips);
  }

  /**
   * The visible chips, plus removed ones kept on screen while they exit.
   *
   * @param chips - Every held chip.
   * @returns The chips to render, in order.
   */
  @action
  chipEntries(
    chips: readonly SelectHeldRow[] | undefined
  ): PresenceEntry<SelectHeldRow>[] {
    return this.#presence.withExits(this.visibleChips(chips), chips);
  }

  /** Converts a held record's id to its chip attribute value. */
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
    return `${this.chipIdPrefix}-${index}-label ${this.chipIdPrefix}-${index}-remove`;
  }

  /** Whether a held chip is locked, read live because chip descriptors are cached per value. */
  @action
  isLockedChip(chip: SelectHeldRow): boolean {
    return this.args.engine.isLockedValue(chip.value);
  }

  /**
   * Returns focus to the query input when the cursor steps past the last chip. `onBoundary` also
   * reports vertical moves, and those must not leave the group.
   *
   * @param direction - The travel direction that hit the boundary.
   * @param axis - The axis the cursor was travelling.
   */
  @action
  exitChipsToInput(
    direction: "forward" | "backward",
    axis: DRovingFocusAxis
  ): void {
    if (axis === "horizontal" && direction === "forward") {
      this.args.focusInput();
    }
  }

  /** Keeps removal focus inside the field; native button activation returns to the input. */
  @action
  handleChipKeydown(
    chip: SelectHeldRow,
    index: number,
    event: KeyboardEvent
  ): void {
    if (event.key === "ArrowDown" || event.key === "ArrowUp") {
      event.preventDefault();
      this.args.focusInput();
      if (!this.args.presenter.isLocked) {
        this.args.showMenu();
      }
      return;
    }

    if (event.key === "Tab") {
      this.args.focusInput();
      return;
    }

    if (this.args.presenter.isLocked || event.isComposing) {
      return;
    }

    if (event.key === "Backspace" || event.key === "Delete") {
      event.preventDefault();
      event.stopPropagation();
      if (this.isLockedChip(chip)) {
        return;
      }
      // Move focus before removing: the removed button unmounts, and its focus would fall to the
      // page.
      if (document.activeElement === event.currentTarget) {
        const neighbour = index > 0 ? index - 1 : 1;
        if (
          makeArray(this.args.value).length === 1 ||
          !this.args.focusChip(neighbour)
        ) {
          this.args.focusInput();
        }
      }
      this.args.engine.deselect(chip.record);
    }
  }

  /**
   * Removes a chip clicked anywhere, its remove button included. Focuses the input before
   * removal so an unmounted button cannot drop focus to the body. A display-only chip lets the
   * click through to the trigger.
   */
  @action
  removeSelected(chip: SelectHeldRow, event?: MouseEvent): void {
    if (!this.args.triggerChipsInteractive) {
      return;
    }
    event?.stopPropagation();
    if (this.args.presenter.isLocked || this.isLockedChip(chip)) {
      return;
    }
    this.args.focusInput();
    this.args.engine.deselect(chip.record);
  }

  /** Reports a focused remove button and scrolls the focused control into view. */
  @action
  handleFieldFocus(event: FocusEvent): void {
    if ((event.target as Element).matches(".d-select__chip-remove")) {
      this.args.onChipFocus?.();
    }
    this.#revealFocused();
  }

  /** Forwards a resize and keeps the focused control in view. */
  @action
  handleFieldResize(): void {
    this.args.onResize?.();
    this.#revealFocused();
  }

  #revealFocused(): void {
    const active = document.activeElement;
    const field = this.#element;
    if (
      !this.args.searchField ||
      !field?.contains(active) ||
      !(active instanceof HTMLElement)
    ) {
      return;
    }
    if (active.matches(".d-select__input")) {
      field.scrollTop = field.scrollHeight;
    } else {
      active.scrollIntoView({ block: "nearest", inline: "nearest" });
    }
  }

  <template>
    <div
      class="d-select__chips
        {{if @searchField '--field'}}
        {{if (and @searchField @searchIcon) '--with-icon'}}
        {{if this.summarized '--summarized'}}"
      {{this.watchField @value (if @selection.isResolved @selection.value)}}
      {{(if @onResize (modifier dOnResize this.handleFieldResize))}}
      {{on "focusin" this.handleFieldFocus}}
    >
      {{#if @searchField}}
        <LabelSink @onActivate={{@focusInput}} />
      {{/if}}
      {{! Removal restores focus here, not through the modifier: once the last chip goes this
        list falls back to the query input, which is outside the group. }}
      <ul
        aria-label={{@engine.text "chipsLabel"}}
        class="d-select__chip-list"
        role="list"
        {{(if
          @triggerChipsInteractive
          (modifier
            dRovingFocus
            tabStop=false
            orientation="horizontal"
            itemSelector=".d-select__chip-remove"
            disabledItems="focusable"
            restoreLostFocus=false
            onBoundary=this.exitChipsToInput
            onRegisterApi=@onRegisterChipRoving
          )
        )}}
      >
        <DAsyncContent @asyncData={{@selection}}>
          <:loading>
            {{#each (this.visibleChips this.chipSkeletons) key="key" as |row|}}
              <li
                class="d-select__chip --loading"
                data-key={{row.key}}
                {{this.resetPresence}}
              >
                {{#if @hasSelectionLoadingBlock}}
                  {{yield to="selectionLoading"}}
                {{else}}
                  <DSkeleton @variant="text" />
                {{/if}}
              </li>
            {{/each}}
          </:loading>
          <:content as |chips|>
            {{#each (this.chipEntries chips) key="key" as |entry|}}
              {{#let
                entry.item entry.index (this.isLockedChip entry.item)
                as |chip index locked|
              }}
                {{! An exiting chip is only a picture of one, out of reach until its exit ends.
                  A pointer can remove a chip from anywhere on it. Keyboard and screen reader
                  users remove it with its button, whose clicks bubble up to the chip. }}
                {{! eslint-disable-next-line ember/template-no-invalid-interactive }}
                <li
                  aria-hidden={{if entry.exiting "true"}}
                  class="d-select__chip
                    {{if locked '--locked'}}
                    {{if entry.exiting '--exiting'}}"
                  data-name={{@engine.getSelectionLabel chip.record}}
                  data-value={{this.chipValue chip}}
                  inert={{entry.exiting}}
                  {{exited entry.done}}
                  {{on "click" (fn this.removeSelected chip)}}
                >
                  {{! Interactive chips are named through the remove button; display-only
                  chips expose their own label text. }}
                  <span
                    aria-hidden={{if @triggerChipsInteractive "true"}}
                    class="d-select__chip-label"
                    id={{unless
                      entry.exiting
                      (concat this.chipIdPrefix "-" index "-label")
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
                  {{#if @triggerChipsInteractive}}
                    <button
                      {{! Names lead with the item, then how to remove it. A locked chip says
                        why it can't be removed. }}
                      aria-disabled={{if
                        (or @presenter.isLocked locked)
                        "true"
                      }}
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
                      class="d-select__chip-remove"
                      tabindex="-1"
                      type="button"
                      {{on "keydown" (fn this.handleChipKeydown chip index)}}
                    >
                      <span
                        class="sr-only"
                        id={{unless
                          entry.exiting
                          (concat this.chipIdPrefix "-" index "-remove")
                        }}
                      >
                        {{#if locked}}
                          {{@engine.text
                            "lockedHint"
                            (hash item=(@engine.getSelectionLabel chip.record))
                          }}
                        {{else}}
                          {{@engine.text "removeHint"}}
                        {{/if}}
                      </span>
                      {{dIcon (if locked "lock" "xmark")}}
                    </button>
                  {{/if}}
                </li>
              {{/let}}
            {{/each}}
          </:content>
        </DAsyncContent>
      </ul>
      {{#if this.moreLabel}}
        <span aria-hidden="true" class="d-select__chips-more">
          {{~this.moreLabel~}}
        </span>
      {{/if}}
      {{#if (and this.summarized this.summary)}}
        {{! The field's name and description already carry the held labels for assistive
          technology; the count is the visual stand-in for the hidden chips. }}
        <span aria-hidden="true" class="d-select__chips-summary">
          {{~this.summary~}}
        </span>
      {{/if}}
      {{#if @fieldRendersInput}}
        <ComboboxQueryInput
          aria-busy={{if
            (if @searchField @engine.serverPending @pending)
            "true"
          }}
          aria-invalid={{if @invalid "true"}}
          aria-required={{this.ariaRequired}}
          class={{if @searchField "d-select__filter"}}
          id={{@id}}
          @ariaOwns={{@ariaOwns}}
          @describedBy={{concat
            (if this.chipHint this.chipHintId)
            " "
            @describedBy
          }}
          @disabled={{@presenter.isDisabled}}
          @displayValue=""
          @editing={{@editing}}
          @engine={{@engine}}
          @expanded={{@expanded}}
          @label={{@label}}
          @labelledBy={{@labelledBy}}
          @listboxId={{@listboxId}}
          @measurePlaceholder={{true}}
          @onBlur={{@onBlur}}
          @onEdit={{@onEdit}}
          @onEscape={{@onEscape}}
          @onOpen={{@showMenu}}
          @onRequestClose={{@closeMenu}}
          @placeholder={{this.inputPlaceholder}}
          @queryDisplay={{@queryDisplay}}
          @registerInput={{@registerInput}}
          @shouldSelectOnFocus={{@shouldSelectOnFocus}}
          {{on "paste" @onPaste}}
          {{this.notePlaceholder this.inputPlaceholder}}
          {{(if
            @shouldCorrectKeyboardOcclusion
            (modifier keepAboveKeyboard @shouldCorrectKeyboardOcclusion)
          )}}
          {{on "keydown" @onInputKeydown capture=true}}
        />
        {{#if @searchIcon}}
          {{#if @searchField}}
            {{dIcon @searchIcon class="d-select__search-icon"}}
          {{/if}}
        {{/if}}
        {{#if this.chipHint}}
          <span class="sr-only" id={{this.chipHintId}}>
            {{this.chipHint}}
          </span>
        {{/if}}
      {{else if @placeholder}}
        {{! Without an inline query input there is nowhere else to say what to do, so an
          empty selection shows the placeholder here instead. }}
        <span class="d-select__placeholder">
          {{@placeholder}}
        </span>
      {{/if}}
    </div>
  </template>
}
