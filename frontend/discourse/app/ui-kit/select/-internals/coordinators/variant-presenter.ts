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

export const SELECT_VARIANTS = {
  typeahead: "typeahead",
  button: "button",
  static: "static",
} as const;

export type SelectVariant =
  (typeof SELECT_VARIANTS)[keyof typeof SELECT_VARIANTS];

interface VariantPresenterArgs extends SelectPresenterArgs {
  value?: SelectValue;
  multiple?: boolean;
  hideSelected?: boolean;
  panelChips?: boolean;
  /** Maximum trigger chips; zero renders only the selected count. */
  maxVisibleChips?: number;
  variant?: SelectVariant;
  /** Draws and drives the select as an item of the menu it sits in. */
  menuItem?: boolean;
}

interface VariantPresenterInit {
  getArgs: () => VariantPresenterArgs;
  engine: SelectEngine;
  shouldRenderInModal: (modalForMobile: boolean) => boolean;
  isExpanded: () => boolean;
  activeListboxId: () => string | undefined;
  /** Whether this session moves real focus through the list for a touch screen reader. */
  usesDirectFocus: () => boolean;
}

export default class VariantPresenter
  extends SelectPresenterBase
  implements OptionsPresenter
{
  #activeListboxId: () => string | undefined;
  #engine: SelectEngine;
  #getArgs: () => VariantPresenterArgs;
  #isExpanded: () => boolean;
  #shouldRenderInModal: (modalForMobile: boolean) => boolean;
  #usesDirectFocus: () => boolean;

  constructor(options: VariantPresenterInit) {
    super(options);
    this.#activeListboxId = options.activeListboxId;
    this.#engine = options.engine;
    this.#getArgs = options.getArgs;
    this.#isExpanded = options.isExpanded;
    this.#shouldRenderInModal = options.shouldRenderInModal;
    this.#usesDirectFocus = options.usesDirectFocus;
  }

  /** The trigger style; defaults to `typeahead`. */
  get variant(): SelectVariant {
    return this.#getArgs().variant ?? SELECT_VARIANTS.typeahead;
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

  get triggerClass(): string {
    const classes = ["d-select__trigger"];
    if (this.isTypeahead) {
      classes.push("--typeahead");
    }
    if (this.#getArgs().multiple) {
      classes.push("--multiple");
    }
    if (this.triggerIsControl) {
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
    } else if (this.isReadonly) {
      classes.push("--readonly");
    }
    return classes.join(" ");
  }

  /** Static/simple mode: a short unsearchable list; a WAI-ARIA select-only combobox. */
  get isStatic(): boolean {
    return this.variant === SELECT_VARIANTS.static;
  }

  /** Whether the search input lives in the panel rather than the trigger or nowhere. */
  get isPanelSearchable(): boolean {
    return !this.isTypeahead && !this.isStatic;
  }

  get triggerIsControl(): boolean {
    return this.isStatic || this.isPanelSearchable;
  }

  /**
   * Whether the root is a disclosure button: the panel-searchable variant, and the mobile
   * typeahead, whose query input lives in the modal the root opens.
   */
  get triggerIsButton(): boolean {
    return this.isPanelSearchable || this.isMobileTypeahead;
  }

  /**
   * Whether the root is the keyboard stop. Only the desktop typeahead keeps focus on an input in
   * the trigger; everywhere else the root is the only thing to Tab to before the overlay opens.
   */
  get triggerTakesFocus(): boolean {
    return this.triggerIsControl || this.isMobileTypeahead;
  }

  get triggerRootRole(): string | undefined {
    if (this.isStatic) {
      return "combobox";
    }
    if (this.triggerIsButton) {
      return "button";
    }
    return undefined;
  }

  get triggerRootTabIndex(): string | undefined {
    // Disabled drops the control from the tab order; readonly stays focusable.
    if (this.isDisabled) {
      return undefined;
    }
    return this.triggerTakesFocus ? "0" : undefined;
  }

  /**
   * The ARIA role for the floated panel, decided by whether the panel owns a controller of its
   * own. Only the panel-searchable variant does; a select-only trigger is itself the combobox and
   * a typeahead keeps its query input in the trigger, so both leave the panel holding nothing but
   * the list. Wrapping that in a `dialog` puts a container between the combobox and the options
   * its `aria-activedescendant` points at, which is not the structure APG describes; `none` keeps
   * the element a presentational wrapper.
   *
   * A searchable panel is a genuine composite surface, which is what
   * {@link triggerRootHasPopup} promises there — dropping the role would make that promise false.
   * Mobile is unaffected either way, since there the panel is a `DModal`.
   */
  get panelContentRole(): FloatContentRole {
    return this.isPanelSearchable ? "dialog" : "none";
  }

  /**
   * `aria-haspopup` names what the trigger opens, and the control variants open different
   * things.
   *
   * `static` is a select-only combobox: its `aria-controls` points at the listbox, and the
   * listbox is what a reader is being sent to — so `listbox` is both correct and consistent
   * with that reference.
   *
   * A button trigger is a disclosure. What it opens is a dialog (the panel, or the mobile
   * typeahead's modal), and that dialog holds a query input as well as the list. Calling it a
   * listbox told a reader to expect a list and hid the input they actually land on.
   */
  get triggerRootHasPopup(): string | undefined {
    if (this.isStatic) {
      return "listbox";
    }
    return this.triggerIsButton ? "dialog" : undefined;
  }

  /**
   * The accessible name for a focusable trigger root — the `role` lives on the `<div>`, so the
   * name must too. The desktop typeahead names its inner `role="combobox"` input instead (via
   * `ComboboxQueryInput @label`), so the root stays unnamed there.
   *
   * An author-supplied name REPLACES name-from-contents, so naming the root with the field label
   * alone made the held value unspeakable: a category picker showing "Support" announced only
   * "Options, button". The value is composed in rather than dropped, because the label still has
   * to say what the control is FOR — the visible text alone would not.
   *
   * A focusable static combobox is the exception: browsers expose its contents as its value
   * and screen readers speak it beside the name, so composing it in read it twice. A disabled
   * one leaves the tab order, and browsers then expose no value, so it keeps the composed name.
   * So does an icon-only one, whose contents hold no text to expose.
   *
   * Multi-select held labels are exposed through a separate description.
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

  get triggerRootControls(): string | undefined {
    return this.triggerTakesFocus && this.#isExpanded()
      ? this.#activeListboxId()
      : undefined;
  }

  /**
   * `aria-disabled` / `aria-readonly` on a focusable trigger root (the
   * `role="combobox"`/`role="button"` `<div>`). The desktop typeahead input carries the native
   * `disabled`/`readonly` attributes instead — a roleless `<div>`'s native attrs mean nothing.
   * A `role="button"` has no `aria-readonly` state, so a readonly button is announced
   * unavailable with `aria-disabled` instead.
   */
  get triggerRootDisabled(): string | undefined {
    const readonlyButton = this.isReadonly && this.triggerIsButton;
    return this.triggerTakesFocus && (this.isDisabled || readonlyButton)
      ? "true"
      : undefined;
  }

  get triggerRootReadonly(): string | undefined {
    // Only the `role="combobox"` static trigger: `aria-readonly` is not a valid state for a
    // `role="button"` trigger (a button announces unavailability with `aria-disabled`), so it is
    // never emitted there.
    return this.isStatic && this.isReadonly ? "true" : undefined;
  }

  /** The resolved caret icon for the current open/closed state. */
  get caretIcon(): string {
    const arg = this.#engine.config.caretIcon;
    if (typeof arg === "string") {
      return arg;
    }
    // A menu item's list opens beside it. The icon is mirrored in right-to-left layouts.
    if (!arg && this.menuItem) {
      return "angle-right";
    }
    return this.#isExpanded()
      ? (arg?.open ?? "angle-up")
      : (arg?.closed ?? "angle-down");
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
      this.triggerIsControl &&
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

  /** The clear control's accessible name — `"Clear all"` for multi, `"Clear selection"` otherwise. */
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

  /** Whether the trigger field contains a query input. */
  get fieldRendersInput(): boolean {
    return this.isDesktopTypeahead;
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
    return count === undefined ? undefined : Math.max(0, Math.floor(count));
  }

  /** Held labels describe display-only triggers, including locked fields. */
  get describeHeldLabels(): boolean {
    return !!this.#getArgs().multiple && !this.triggerChipsInteractive;
  }

  /** Stable removal model for drivers, including when expected selection markup is missing. */
  get selectionRemovalSurface():
    | "trigger-chips"
    | "panel-chips"
    | "strip"
    | "selected-rows" {
    if (this.isDesktopTypeahead) {
      return this.triggerChipsInteractive ? "trigger-chips" : "strip";
    }
    if (!this.panelListsSelection) {
      return "selected-rows";
    }
    return this.isStatic ? "strip" : "panel-chips";
  }

  /** Local control lists already expose held rows with checked states. */
  get selectionStripEligible(): boolean {
    return (
      this.describeHeldLabels &&
      (this.isStatic || this.isDesktopTypeahead) &&
      this.#engine.hasValue &&
      (this.isDesktopTypeahead || this.panelListsSelection)
    );
  }

  /**
   * Whether the panel lists held records, as field chips or a static strip. It does where its list
   * cannot show every held record (a modal covers the trigger, an async page may lack them, or
   * `@hideSelected` drops their rows) and when the consumer opts in; elsewhere the selected rows
   * already show them. Independent of the value, so picking the first record never remounts the
   * field.
   */
  get panelListsSelection(): boolean {
    const args = this.#getArgs();
    return (
      this.overlayIsModal ||
      this.#engine.isAsync ||
      !!args.hideSelected ||
      !!args.panelChips
    );
  }

  /** Compact and overflow controls announce the entire held count. */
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

  /** Mobile typeahead: the query input lives inside the modal (the trigger only shows the value). */
  get isMobileTypeahead(): boolean {
    return this.isTypeahead && this.overlayIsModal;
  }

  /**
   * Whether roving uses the `active-descendant` strategy — the combobox controller keeps DOM
   * focus and `aria-activedescendant` drives the highlight — rather than `roving-tabindex`
   * through the options. The controller is the query input for `typeahead` and the trigger
   * `<div>` for desktop `static` (a WAI-ARIA select-only combobox). Only **static in the mobile
   * modal** roves the tabindex: its list lives in an `aria-modal` dialog, so DOM focus must move
   * into the listbox rather than stay on the out-of-modal trigger.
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
  get rovingNonTypeaheadKey(): string {
    return `${this.#engine.queryKey}::${this.#engine.atMaximum}`;
  }

  /**
   * The fallback is the whole distinction between the four values: `button` restores a held
   * value but highlights nothing without one, so it cannot share `typeahead`'s.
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

  /**
   * Whether any held id is displaying as an unresolved fallback, stamped on the trigger as
   * `data-unresolved`. The state is otherwise expressed differently per variant — a muted span
   * for a chip or a control, but only the input's value text on a desktop typeahead, where
   * there is no element to mark — so this is the one hook that reads the same everywhere.
   */
  get hasUnresolvedSelection(): boolean {
    return this.#engine.hasUnresolvedSelection;
  }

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
    return this.fieldRendersInput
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
    return this.caption && !this.fieldRendersInput
      ? undefined
      : this.placeholder;
  }

  /** The filter input's prompt. */
  get searchPlaceholderText(): string {
    return this.#engine.text("searchPlaceholder");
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
    return this.isTypeahead ? items : this.rovingNonTypeaheadKey;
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
