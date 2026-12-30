import { assert } from "@ember/debug";
import { guidFor } from "@ember/object/internals";
import type { FloatContentRole } from "discourse/float-kit/lib/constants";
import { bind } from "discourse/lib/decorators";
import type { DRovingFocusEntry } from "discourse/ui-kit/modifiers/d-roving-focus";
import type { SelectionNavigationTarget } from "discourse/ui-kit/select/-internals/coordinators/field-keyboard";
import SelectPresenterBase, {
  type OptionsPresenter,
  type SelectPresenterArgs,
} from "discourse/ui-kit/select/-internals/coordinators/select-presenter-base";
import SelectEngine, {
  type SelectValue,
} from "discourse/ui-kit/select/select-engine";

/** The trigger styles `@variant` accepts. */
export const SELECT_VARIANTS = {
  typeahead: "typeahead",
  button: "button",
  static: "static",
} as const;

/** One of {@link SELECT_VARIANTS}. */
export type SelectVariant =
  (typeof SELECT_VARIANTS)[keyof typeof SELECT_VARIANTS];

/** Where each direction an icon name can end in points, in degrees clockwise from right. */
const CARET_DIRECTIONS: Record<string, number> = {
  right: 0,
  down: 90,
  left: 180,
  up: 270,
};

/**
 * Icon families whose directions are one glyph turned, and whose sideways glyphs right-to-left
 * layouts mirror (`rtl.scss`), which the stylesheet's quarter turns rely on. Other pairs swap.
 */
const TURNING_CARETS = new Set([
  "angle",
  "angles",
  "arrow",
  "caret",
  "chevron",
]);

/** The caret modifier for each clockwise turn from the closed glyph to the open one. */
const CARET_TURNS: Record<number, string> = {
  90: "--turn-cw",
  180: "--turn-half",
  270: "--turn-ccw",
};

/**
 * The modifier that turns the closed caret into the open one, when the two are one glyph of
 * {@link TURNING_CARETS} pointing two ways, such as `angle-down` and `angle-up`.
 *
 * @param closed - The icon shown while the list is closed.
 * @param open - The icon shown while the list is open.
 * @returns The turn modifier, or `undefined` when the open glyph has to replace the closed one.
 */
function caretTurn(closed: string, open: string): string | undefined {
  const from = /^(.+)-(up|down|left|right)$/.exec(closed);
  const to = /^(.+)-(up|down|left|right)$/.exec(open);
  if (!from || !to || from[1] !== to[1] || !TURNING_CARETS.has(from[1]!)) {
    return undefined;
  }
  const degrees =
    (CARET_DIRECTIONS[to[2]!]! - CARET_DIRECTIONS[from[2]!]! + 360) % 360;
  return CARET_TURNS[degrees];
}

interface DSelectPresenterArgs extends SelectPresenterArgs {
  /** The held value. */
  value?: SelectValue;
  /** Whether the select holds several values. */
  multiple?: boolean;
  /** Whether held options are left out of the results. */
  hideSelected?: boolean;
  /** Whether held records are listed in the panel even when the list can show them all. */
  panelChips?: boolean;
  /** The query length a search needs; a minimum can hide every held row. */
  minChars?: number;
  /** Maximum trigger chips; zero renders only the selected count. */
  maxVisibleChips?: number;
  /** The trigger style. Defaults to `"typeahead"`. */
  variant?: SelectVariant;
  /** Draws and drives the select as an item of the menu it sits in. */
  menuItem?: boolean;
}

interface DSelectPresenterInit {
  /** Reads the component's live arguments. */
  getArgs: () => DSelectPresenterArgs;
  /** The select's engine. */
  engine: SelectEngine;
  /** Whether the list opens in a modal, as the menu service decides for this device. */
  shouldRenderInModal: (modalForMobile: boolean) => boolean;
  /** Whether the list is open. */
  isExpanded: () => boolean;
  /**
   * The id of the listbox while one is rendered, so the trigger never points at a missing element.
   */
  activeListboxId: () => string | undefined;
  /** Whether this session moves real focus through the list for a touch screen reader. */
  usesDirectFocus: () => boolean;
}

/** `DSelect`'s presentation: its variant (typeahead, button or static) and the matching ARIA. */
export default class DSelectPresenter
  extends SelectPresenterBase
  implements OptionsPresenter
{
  #activeListboxId: () => string | undefined;
  #engine: SelectEngine;
  #getArgs: () => DSelectPresenterArgs;
  #isExpanded: () => boolean;
  #shouldRenderInModal: (modalForMobile: boolean) => boolean;
  #usesDirectFocus: () => boolean;
  #variant: SelectVariant;

  /**
   * @param options - The engine, the component's arguments, and the open state the presenter reads.
   */
  constructor(options: DSelectPresenterInit) {
    super(options);
    this.#activeListboxId = options.activeListboxId;
    this.#engine = options.engine;
    this.#getArgs = options.getArgs;
    this.#isExpanded = options.isExpanded;
    this.#shouldRenderInModal = options.shouldRenderInModal;
    this.#usesDirectFocus = options.usesDirectFocus;
    this.#variant = this.#variantArg;
  }

  /**
   * The trigger style; defaults to `typeahead`. It decides which element holds focus and takes the
   * keys, so it can't change once the select is created.
   */
  get variant(): SelectVariant {
    assert(
      "DSelect: `@variant` can't change once the select is created. Render a new select instead.",
      this.#variantArg === this.#variant
    );
    return this.#variant;
  }

  /** Whether the select is an item of the menu it sits in, opening its list beside the row. */
  get menuItem(): boolean {
    return !!this.#getArgs().menuItem;
  }

  /** Only a menu item's list wraps, as a submenu's does. */
  get wrapsNavigation(): boolean {
    return this.menuItem;
  }

  /** Whether the selected variant uses the typeahead query-input machinery. */
  get isTypeahead(): boolean {
    return this.variant === SELECT_VARIANTS.typeahead;
  }

  /**
   * The trigger's classes: its block, and modifiers for a typeahead, a multi-select and a trigger
   * that is itself the control.
   */
  get triggerClass(): string {
    const classes = ["d-select__trigger"];
    if (this.isTypeahead) {
      classes.push("--typeahead");
    }
    if (this.#getArgs().multiple) {
      classes.push("--multiple");
    }
    if (this.#triggerIsControl) {
      classes.push("--control");
    }
    if (this.iconOnly) {
      classes.push("--icon-only");
    }
    if (this.menuItem) {
      classes.push("--menu-item");
    }
    if (this.isDisabled) {
      classes.push("--disabled");
    }
    if (this.#engine.hasValue) {
      classes.push("--has-value");
    }
    return classes.join(" ");
  }

  /** Static/simple mode: a short unsearchable list; a WAI-ARIA select-only combobox. */
  get isStatic(): boolean {
    const isStatic = this.variant === SELECT_VARIANTS.static;
    assert(
      "DSelect: `@minChars` waits for typed characters, and a static select has no search field.",
      !isStatic || !this.#getArgs().minChars
    );
    return isStatic;
  }

  /** Whether the search input lives in the panel rather than the trigger or nowhere. */
  get isPanelSearchable(): boolean {
    return !this.isTypeahead && !this.isStatic;
  }

  get #variantArg(): SelectVariant {
    return this.#getArgs().variant ?? SELECT_VARIANTS.typeahead;
  }

  get #triggerIsControl(): boolean {
    return this.isStatic || this.isPanelSearchable;
  }

  /**
   * Whether the root is a disclosure button: the panel-searchable variant, and the mobile
   * typeahead, whose query input lives in the modal the root opens.
   */
  get #triggerIsButton(): boolean {
    return this.isPanelSearchable || this.isMobileTypeahead;
  }

  /**
   * Whether the root is the keyboard stop. Only the desktop typeahead keeps focus on an input in
   * the trigger; everywhere else the root is the only thing to Tab to before the overlay opens.
   */
  get triggerTakesFocus(): boolean {
    return this.#triggerIsControl || this.isMobileTypeahead;
  }

  /**
   * The trigger root's role: `combobox` for a static select, `button` for a button trigger, and
   * none when the input inside is the control.
   */
  get triggerRootRole(): string | undefined {
    if (this.isStatic) {
      return "combobox";
    }
    if (this.#triggerIsButton) {
      return "button";
    }
    return undefined;
  }

  /**
   * The trigger root's `tabindex`: `"0"` when the root takes focus, and none when disabled or when
   * the input inside takes focus.
   */
  get triggerRootTabIndex(): string | undefined {
    // Disabled drops the control from the tab order.
    if (this.isDisabled) {
      return undefined;
    }
    return this.triggerTakesFocus ? "0" : undefined;
  }

  /**
   * `dialog` for the panel that holds its own filter input; `none` elsewhere, so nothing sits
   * between the combobox and its options.
   */
  get panelContentRole(): FloatContentRole {
    return this.isPanelSearchable ? "dialog" : "none";
  }

  /**
   * `listbox` for a static combobox, and none elsewhere. A button root names no pop-up type even
   * though it opens a dialog: with one, a screen reader can present it as a pop-up button and
   * leave out its expanded state, which matters more to users than the popup's type. The dialog
   * names itself as it opens.
   */
  get triggerRootHasPopup(): string | undefined {
    return this.isStatic ? "listbox" : undefined;
  }

  /**
   * The focusable root's name: the label plus the held value, since an explicit name replaces
   * name-from-contents. A focusable static combobox already exposes its contents, so it gets the
   * label alone, unless it is disabled or icon-only. Multi-select labels go in a description.
   */
  get triggerRootLabel(): string | undefined {
    if (!this.triggerTakesFocus || this.ariaLabelledBy) {
      return undefined;
    }
    if (
      this.#getArgs().multiple ||
      !this.showsValue ||
      this.#contentsAreValue
    ) {
      return this.selectionLabel;
    }
    return (
      this.#engine.text("labelWithValue", {
        label: this.ariaLabelText ?? "",
        value: this.fallbackSelectionLabel,
      }) || undefined
    );
  }

  /** The listbox id for a focusable root's `aria-controls`, only while it is expanded. */
  get triggerRootControls(): string | undefined {
    return this.triggerTakesFocus && this.#isExpanded()
      ? this.#activeListboxId()
      : undefined;
  }

  /**
   * `aria-disabled` on a focusable trigger root (the `role="combobox"`/`role="button"` `<div>`).
   * The desktop typeahead input carries the native `disabled` attribute instead: a roleless
   * `<div>`'s native attributes mean nothing.
   */
  get triggerRootDisabled(): string | undefined {
    return this.triggerTakesFocus && this.isDisabled ? "true" : undefined;
  }

  /**
   * The resolved caret icon for the current open/closed state. A pair that is one glyph
   * pointing two ways keeps the closed glyph, and {@link caretTurn} turns it instead.
   */
  get caretIcon(): string {
    const arg = this.#engine.config.caretIcon;
    if (typeof arg === "string") {
      return arg;
    }
    // A menu item's list opens beside it. The icon is mirrored in right-to-left layouts.
    if (!arg && this.menuItem) {
      return "angle-right";
    }
    const closed = arg?.closed ?? "angle-down";
    const open = arg?.open ?? "angle-up";
    // The open state is read only when the glyph swaps, so opening never re-renders a caret
    // that turns, and the turn can animate.
    return !caretTurn(closed, open) && this.#isExpanded() ? open : closed;
  }

  /**
   * The modifier that turns the caret while the list is open, so the glyph is not replaced and
   * the stylesheet can animate the turn.
   */
  get caretTurn(): string | undefined {
    const arg = this.#engine.config.caretIcon;
    if (typeof arg === "string" || (!arg && this.menuItem)) {
      return undefined;
    }
    return caretTurn(arg?.closed ?? "angle-down", arg?.open ?? "angle-up");
  }

  /** The caret shows unless a consumer explicitly opts out (icon-only triggers). */
  get showCaret(): boolean {
    return this.#engine.config.showCaret ?? true;
  }

  /**
   * Whether to render a label-less trigger. Effective only on the `button`/`static` single-select
   * variants; on a `typeahead` (editable input) or `multiple` (chips are the display) the arg is
   * inert. Config resolution ignores it with a warning when no icon or accessible label resolves.
   */
  get iconOnly(): boolean {
    return (
      !!this.#engine.config.iconOnly &&
      this.#triggerIsControl &&
      !this.#getArgs().multiple
    );
  }

  /** The resolved decorative leading trigger icon. */
  get icon(): string | undefined {
    return this.#engine.config.icon;
  }

  /** Whether the clear control renders: opted in, something selected, and not locked. */
  get showClear(): boolean {
    return (
      this.#engine.config.clearMode === "button" &&
      this.#engine.hasRemovableValue &&
      !this.isLocked
    );
  }

  /**
   * The clear control's accessible name — `"Clear all"` for multi, `"Clear selection"` otherwise.
   */
  get clearLabel(): string {
    return this.#engine.text(this.#getArgs().multiple ? "clearAll" : "clear");
  }

  /**
   * Whether the overlay renders as a mobile modal (an `aria-modal` dialog) rather than an
   * inline popover. Delegates to the `menu` service — the exact decision `<DMenu>` makes — so
   * the trigger's mobile/desktop behavior can never drift from what the overlay actually
   * renders. DSelect always opts into `@modalForMobile`, so it asks with `true`.
   */
  get overlayIsModal(): boolean {
    return this.#shouldRenderInModal(true);
  }

  /** Desktop typeahead: the query input lives in the trigger (host DOM). */
  get isDesktopTypeahead(): boolean {
    return this.isTypeahead && !this.overlayIsModal;
  }

  /** Only uncapped desktop typeaheads offer removal in the trigger. */
  get triggerChipsInteractive(): boolean {
    return this.isDesktopTypeahead && this.maxVisibleChips === undefined;
  }

  /** Compact fields enter the panel strip; uncapped fields enter their trigger chips. */
  get previousKeyTarget(): SelectionNavigationTarget {
    if (!this.isDesktopTypeahead) {
      return undefined;
    }
    return this.triggerChipsInteractive ? "chips" : "strip";
  }

  /** The trigger's chip budget; undefined preserves all chips. */
  get maxVisibleChips(): number | undefined {
    const count = this.#getArgs().maxVisibleChips;
    return count == null ? undefined : Math.max(0, Math.floor(count));
  }

  /** Held labels describe display-only triggers, including locked fields. */
  get describeHeldLabels(): boolean {
    return !!this.#getArgs().multiple && !this.triggerChipsInteractive;
  }

  /**
   * Where test drivers remove a held value, stated even when that markup is missing; a single
   * select has none.
   */
  get selectionRemovalSurface():
    | "trigger-chips"
    | "panel-chips"
    | "strip"
    | "selected-rows"
    | undefined {
    if (!this.#getArgs().multiple) {
      return undefined;
    }
    if (this.isDesktopTypeahead) {
      return this.triggerChipsInteractive ? "trigger-chips" : "strip";
    }
    if (!this.panelListsSelection) {
      return "selected-rows";
    }
    return this.isStatic ? "strip" : "panel-chips";
  }

  /**
   * Whether the open panel shows the held values as a strip: a compact desktop typeahead, or a
   * static list whose rows can't show them all.
   */
  get selectionStripEligible(): boolean {
    return (
      this.describeHeldLabels &&
      this.#engine.hasValue &&
      (this.isDesktopTypeahead || (this.isStatic && this.panelListsSelection))
    );
  }

  /**
   * Whether the panel lists held records, as field chips or a static strip. It does where its list
   * cannot show every held record (a modal covers the trigger, an async page may lack them,
   * `@hideSelected` drops their rows, or `@minChars` hides the list) and when the consumer opts
   * in; elsewhere the selected rows already show them. Independent of the value, so picking the first record never remounts the
   * field.
   */
  get panelListsSelection(): boolean {
    const args = this.#getArgs();
    return (
      this.overlayIsModal ||
      this.#engine.isAsync ||
      !!args.hideSelected ||
      !!args.minChars ||
      !!args.panelChips
    );
  }

  /**
   * What a caption named by `@ariaLabelledBy` is followed by: the held value of a single select, or
   * the count of a compact multiple one. The caption replaces `label`, so the value the composed
   * names carry has to be spoken after it. A focusable static combobox that shows its value as text
   * already exposes it, so it gets none, as in {@link triggerRootLabel}.
   */
  get labelledValue(): string | undefined {
    if (this.#getArgs().multiple) {
      if (this.maxVisibleChips === undefined) {
        return undefined;
      }
      const value = this.#engine.value;
      return (
        this.#engine.text("selectedCount", {
          count: Array.isArray(value) ? value.length : 0,
        }) || undefined
      );
    }
    if (!this.showsValue || this.#contentsAreValue) {
      return undefined;
    }
    return this.fallbackSelectionLabel;
  }

  /** The caption the trigger draws at its start, which names the control. */
  get caption(): string | undefined {
    const caption = this.#engine.text("caption") || undefined;
    if (caption) {
      assert(
        "DSelect: a caption text names the control, so it can't be combined with @ariaLabelledBy",
        !super.ariaLabelledBy
      );
      assert(
        "DSelect: an @iconOnly trigger has no room for a caption text",
        !this.iconOnly
      );
    }
    return caption;
  }

  /** The id of the drawn caption, unique to this select. */
  get captionId(): string {
    return `d-select-caption-${guidFor(this)}`;
  }

  /** A drawn caption names the control through the same path as `@ariaLabelledBy`. */
  get ariaLabelledBy(): string | undefined {
    return super.ariaLabelledBy ?? (this.caption ? this.captionId : undefined);
  }

  /** Whether the drawn caption is what names the control, rather than `@ariaLabelledBy`. */
  get captionIsName(): boolean {
    return this.ariaLabelledBy === this.captionId;
  }

  /** The held value's label; a compact multi-select gives its count label instead. */
  get selectionLabel(): string | undefined {
    if (this.#getArgs().multiple && this.maxVisibleChips !== undefined) {
      const value = this.#engine.value;
      return (
        this.#engine.text("labelWithCount", {
          label: this.ariaLabelText ?? "",
          count: Array.isArray(value) ? value.length : 0,
        }) || undefined
      );
    }
    return this.ariaLabelText;
  }

  /**
   * Mobile typeahead: the query input lives inside the modal (the trigger only shows the value).
   */
  get isMobileTypeahead(): boolean {
    return this.isTypeahead && this.overlayIsModal;
  }

  /**
   * Whether the controller keeps DOM focus and `aria-activedescendant` drives the highlight.
   * False for static in the mobile modal and for a touch screen reader session, where real focus
   * moves through the options.
   */
  get usesActiveRoving(): boolean {
    return !this.#usesDirectFocus() && !(this.isStatic && this.overlayIsModal);
  }

  /**
   * Whether to auto-highlight the first option on open. True for `typeahead`
   * (match-as-you-type) and desktop `static` (a select-only combobox — APG expects the
   * first/selected option active on open); static in the mobile modal instead moves DOM focus
   * onto the selected or first option (see `focusModalEntry`), and `button` waits for the user to
   * filter or arrow.
   *
   * Suppressed at the cap: every unselected option is disabled, so only selected rows could seed
   * entry, and auto-highlighting one would arm Enter to `deselect` and silently
   * drop a value — the same hazard {@link shouldActivateSelected} avoids for `multiple`.
   */
  get shouldAutoActivateFirst(): boolean {
    return (
      !this.#engine.atMaximum &&
      (this.isTypeahead || (this.isStatic && !this.overlayIsModal))
    );
  }

  /**
   * The reconcile key for a non-typeahead surface, where re-running on every render would reset
   * the user's arrow position. Typeahead keys on its freshly rebuilt records array instead (it
   * re-seeds on each keystroke), but a `button`/`static` list only needs to re-reconcile when the
   * entry policy changes: the filter, reload nonce, or cap state. Reconciliation preserves a
   * surviving cursor even when the cap disables its row.
   */
  get #rovingNonTypeaheadKey(): string {
    return `${this.#engine.queryKey}::${this.#engine.atMaximum}`;
  }

  /**
   * Where the cursor lands when the list opens. `button` lands on a held value or nothing;
   * typeahead falls back to the first row.
   */
  get entryFocus(): DRovingFocusEntry {
    if (this.#usesDirectFocus()) {
      return "none";
    }
    if (this.shouldActivateSelected) {
      return this.shouldAutoActivateFirst
        ? "selected-or-first"
        : "selected-or-none";
    }
    return this.shouldAutoActivateFirst ? "first" : "none";
  }

  /** The single held value's label, or the none option's label when it holds nothing. */
  get fallbackSelectionLabel(): string {
    return (
      this.heldNoneLabel ??
      this.#engine.getSingleSelectionLabel(this.#engine.value)
    );
  }

  /** The none option's label while an empty single select shows it as its value. */
  get heldNoneLabel(): string | null {
    return this.#engine.heldNoneLabel;
  }

  /** Whether the field shows a value: a chosen one, or none standing for an empty one. */
  get showsValue(): boolean {
    return this.#engine.hasValue || this.heldNoneLabel !== null;
  }

  /**
   * The multi-select field's prompt: the placeholder while nothing is held, then the add-more
   * prompt. Only a field with an input shows the add-more prompt; elsewhere the chips stand alone.
   */
  get queryPlaceholder(): string | undefined {
    if (!this.#engine.hasValue) {
      return this.#engine.pending ? undefined : this.triggerPlaceholder;
    }
    return this.isDesktopTypeahead
      ? (this.#addMorePlaceholder() ?? undefined)
      : undefined;
  }

  /**
   * The panel field's prompt. A mobile typeahead multi-select modal stands in for the desktop
   * field, so it shows the same prompts; where they don't apply it keeps the search prompt.
   */
  get panelPlaceholder(): string | undefined {
    if (!(this.isMobileTypeahead && this.#getArgs().multiple)) {
      return this.searchPlaceholderText;
    }
    if (!this.#engine.pending && !this.isLocked) {
      if (!this.#engine.hasValue) {
        return this.placeholder;
      }
      const prompt = this.#addMorePlaceholder();
      if (prompt !== null) {
        return prompt;
      }
    }
    return this.searchPlaceholderText;
  }

  /** The trigger's prompt while nothing is held. A drawn caption replaces it outside an input. */
  get triggerPlaceholder(): string | undefined {
    return this.caption && !this.isDesktopTypeahead
      ? undefined
      : this.placeholder;
  }

  /** The search field's prompt, which says a waiting update is running. */
  get searchPlaceholderText(): string {
    return this.#engine.text(
      this.#engine.pending ? "updatingSelection" : "searchPlaceholder"
    );
  }

  /**
   * Whether the browser exposes the trigger's contents as its value: a focusable static
   * combobox that shows its value as text, so its name must not repeat it.
   */
  get #contentsAreValue(): boolean {
    return this.isStatic && !this.isDisabled && !this.iconOnly;
  }

  /** Keeps typeahead reconciliation keyed to the displayed array. */
  @bind
  rovingItemsKey(items: readonly unknown[]): readonly unknown[] | string {
    return this.isTypeahead ? items : this.#rovingNonTypeaheadKey;
  }

  /**
   * The prompt after held records, or `null` while no further record can be added. A bound that
   * doesn't apply (no `minimum`, or uncapped `maximum`) is left out of the values, because a
   * translation can't render a missing bound.
   */
  #addMorePlaceholder(): string | null {
    const engine = this.#engine;
    if (
      !this.#getArgs().multiple ||
      !engine.hasValue ||
      engine.atMaximum ||
      engine.pending ||
      this.isLocked
    ) {
      return null;
    }
    const values: Record<string, number> = { selected: engine.selectedCount };
    if (engine.minimum > 0) {
      values.minimum = engine.minimum;
    }
    if (engine.maximum != null) {
      values.maximum = engine.maximum;
    }
    return engine.text("addMorePlaceholder", values);
  }
}
