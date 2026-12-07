import Component from "@glimmer/component";
import { DEBUG } from "@glimmer/env";
import { cached } from "@glimmer/tracking";
import { assert, warn } from "@ember/debug";
import { associateDestroyableChild } from "@ember/destroyable";
import { hash } from "@ember/helper";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import { guidFor } from "@ember/object/internals";
import Owner, { getOwner } from "@ember/owner";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import didUpdate from "@ember/render-modifiers/modifiers/did-update";
import willDestroy from "@ember/render-modifiers/modifiers/will-destroy";
import { cancel, schedule } from "@ember/runloop";
import { service } from "@ember/service";
import { TrackedAsyncData } from "ember-async-data";
import { modifier } from "ember-modifier";
import DMenu from "discourse/float-kit/components/d-menu";
import type { MenuOptions } from "discourse/float-kit/lib/constants";
import type Menu from "discourse/float-kit/services/menu";
import type A11y from "discourse/services/a11y";
import type { CapabilitiesService } from "discourse/services/capabilities";
import DAsyncContent from "discourse/ui-kit/d-async-content";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dElement from "discourse/ui-kit/helpers/d-element";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import InteractionCoordinator, {
  type SelectOpenOn,
} from "discourse/ui-kit/select/-internals/coordinators/interaction-coordinator";
import SelectHost, {
  type SelectHostArgs,
} from "discourse/ui-kit/select/-internals/coordinators/select-host";
import VariantPresenter, {
  type SelectVariant,
} from "discourse/ui-kit/select/-internals/coordinators/variant-presenter";
import type { SelectConfig } from "discourse/ui-kit/select/-internals/engine/customizations";
import { assertNoRemovedTextArgs } from "discourse/ui-kit/select/-internals/engine/select-texts";
import keepAboveKeyboard from "discourse/ui-kit/select/-internals/modifiers/keep-above-keyboard";
import ComboboxQueryInput from "discourse/ui-kit/select/-internals/parts/combobox-query-input";
import MultiChips from "discourse/ui-kit/select/-internals/parts/multi-chips";
import SelectPanel, {
  type SelectPanelState,
} from "discourse/ui-kit/select/-internals/parts/select-panel";
import SingleTriggerDisplay from "discourse/ui-kit/select/-internals/parts/single-trigger-display";
import TriggerFrame from "discourse/ui-kit/select/-internals/parts/trigger-frame";
import WindowedOptionList from "discourse/ui-kit/select/-internals/parts/windowed-option-list";
import type {
  SelectClearMode,
  SelectCoreTexts,
  SelectEngineInit,
  SelectGroupInfo,
  SelectHeldRow,
  SelectKindTexts,
  SelectResolvedOption,
  SelectTextWrapper,
  SelectValue,
} from "discourse/ui-kit/select/select-engine";

export type { SelectVariant } from "discourse/ui-kit/select/-internals/coordinators/variant-presenter";

export type { SelectPasteContext } from "discourse/ui-kit/select/-internals/coordinators/select-host";

/** DSelect's arguments and blocks, which recipes reuse for the ones they forward. */
export interface DSelectSignature {
  Args: {
    value?: SelectValue;
    multiple?: boolean;
    /**
     * Maximum chips displayed in a multi trigger. Zero shows only the held count;
     * positive values show the first N chips and a +K badge. Removal moves to the panel.
     */
    maxVisibleChips?: number;
    /**
     * Parses pasted text into a batch of records or options. Nullish results preserve native
     * paste; arrays add the pickable ones and clear the original query, so a disabled or action
     * option is skipped. Async results lose authority to newer selection intent; newer typing
     * and sessions keep their query.
     */
    parsePaste?: SelectHostArgs["parsePaste"];
    /** The select's recipe or family, fixed at construction. */
    kind?: string;
    /**
     * Temporary compatibility alias for the deprecated modifySelectKit bridge and legacy CSS;
     * not a customization key.
     */
    legacyKind?: string | string[];
    /** Declares recipe config keys and their live base values. Requires `@kind`; core keys are reserved. */
    kindConfig?: Record<string, unknown>;
    /**
     * Every text the select draws or speaks, by key: a translated string, `{ translationKey }`
     * for a translation, or a function of the text's values. Each entry merges over the recipe's
     * and the engine's defaults; `""` means the place shows nothing.
     */
    texts?: SelectCoreTexts;
    /**
     * A recipe's texts: defaults for engine texts and its own. A recipe built on another may pass
     * a list, lowest first, so its functions can read or defer to the inner recipe's entries (see
     * `SelectKindTexts`). Requires `@kind`; the recipe's own keys are fixed at construction.
     */
    kindTexts?: SelectKindTexts;
    /**
     * A recipe's final say over a text, run once on the result of every layer. Requires `@kind`;
     * keys are fixed at construction, and texts that name a control can't be wrapped.
     */
    kindTextWrappers?: Readonly<Record<string, SelectTextWrapper | undefined>>;
    /** The call-site name used for customization and menu identity. */
    identifier?: string;
    /** A recipe's own data, passed to customizations as `context.kindContext`. */
    kindContext?: object;
    /**
     * The call site's data, passed to customizations as `context.instanceContext`. A recipe forwards the
     * one it was given.
     */
    instanceContext?: object;
    /**
     * What the user chooses among: records as they are, or records wrapped with `selectOption`
     * for settings, or a function of the resolved config returning them. Settings are named
     * arguments, never a hash here.
     */
    options?: SelectEngineInit["options"];
    load?: SelectEngineInit["load"];
    /** Loader inputs, compared by own keys to reload the list: arrays by their elements, other values by identity. */
    loadContext?: SelectEngineInit["loadContext"];
    filterBy?: SelectEngineInit["filterBy"];
    valueField?: string;
    /** Maps an id to the key that decides identity, such as a lowercasing one for usernames. Ids match exactly without it. Read once. */
    normalizeKey?: SelectEngineInit["normalizeKey"];
    labelField?: string;
    /** Record field holding each option's icon name. Without it, an option has an icon only when given one. */
    iconField?: string;
    /** Record field holding each option's description. Without it, an option has a description only when given one. */
    descriptionField?: string;
    valueRecords?: SelectEngineInit["valueRecords"];
    resolveValue?: SelectEngineInit["resolveValue"];
    resolveValues?: SelectEngineInit["resolveValues"];
    allowCreate?: SelectEngineInit["allowCreate"];
    createOption?: SelectEngineInit["createOption"];
    createUnresolvedRecord?: SelectEngineInit["createUnresolvedRecord"];
    /**
     * Options listed before the source's, or after every option with `position: "end"`; never
     * filtered by the query or seen by content steps.
     */
    extraOptions?: SelectEngineInit["extraOptions"];
    /**
     * Groups the options: a field name or `(record, config) => key`. A group with no header of
     * either kind gets an unlabeled divider, unless `@groupDividers` is false. A `@load` source
     * groups consecutive options, so pages only append. Recomputed after filtering, so an empty
     * group draws nothing.
     */
    groupBy?: SelectEngineInit["groupBy"];
    /** False groups rows without drawing dividers between groups. Read once, like `@groupBy`. */
    groupDividers?: SelectEngineInit["groupDividers"];
    /**
     * `(key, options, config) => text | actionOption | null` builds a group's header: text
     * renders a presentational header, an option with `onSelect` a navigable action option. The
     * `<:groupHeader>` block draws either kind.
     */
    groupHeader?: SelectEngineInit["groupHeader"];
    /**
     * Builds a group's footer, like `@groupHeader`, drawn by `<:groupFooter>`. A `@load`
     * source shows its last group's footer once no more options can load.
     */
    groupFooter?: SelectEngineInit["groupFooter"];
    /**
     * Called when the value changes, with the whole next value (every held id in a multi-select),
     * its resolved records, and `{ reason, config }`. A re-pick of the held value is no change.
     */
    onChange?: SelectHostArgs["onChange"];
    /**
     * Called for the values picked, a held one picked again included, after `@onChange`. Takes
     * the same arguments; a multi-select reports arrays, one call per change.
     */
    onSelect?: SelectHostArgs["onSelect"];
    /**
     * Called for the values that left the selection, by removal, clear or replacement, after
     * `@onChange` and before `@onSelect`.
     */
    onDeselect?: SelectHostArgs["onDeselect"];
    /**
     * A decorative trailing icon in a search field that is not the trigger: the `button` panel's
     * field and the mobile modal's. A desktop `typeahead` trigger is its own search field and
     * never shows it; `static` has no search.
     */
    searchIcon?: string;
    /**
     * Id of a visible caption that names the control, for a field whose caption is already on
     * the page. It replaces `texts.ariaLabel` on every part of the control, and the held value, or
     * the count of a compact multiple select, is read after it. An enabled static trigger that shows
     * its value as text reads it from its contents instead.
     */
    ariaLabelledBy?: string;
    /**
     * Identity and description for the element that actually carries `role="combobox"`, which
     * differs by variant: the trigger root on `static`, the query input otherwise. Passing them
     * as `...attributes` instead would land them on the wrapper, where a `<label for>` resolves
     * to nothing and a description is never announced.
     *
     * `@describedBy` is merged with the component's own description ids rather than replacing
     * them.
     */
    id?: string;
    describedBy?: string;
    /** Marks the control invalid (`aria-invalid`), for a form that owns the validation. */
    invalid?: boolean;
    /**
     * How many placeholder rows the loading skeleton shows. By default a reload mirrors the rows
     * it replaces, so the panel keeps its size.
     */
    skeletonCount?: number;
    /**
     * Shows a status line, with a spinner, above the loading skeleton, for a source slow enough
     * to need it. Its wording is `texts.loadingLabel`. Off by default.
     */
    loadingStatus?: boolean;
    /**
     * Icon marking the held options. A single select shows a check by default, with room for it
     * only while it holds a value or its none option, and `false` leaves it without a marker. A
     * multi-select draws a checkbox on every option by default, and `false` asserts there.
     */
    selectedIcon?: string | false | null;
    /**
     * The trigger style. `"typeahead"` (default) makes the trigger itself a
     * `role="combobox"` input; `"button"` keeps a button trigger with the filter in the
     * panel; `"static"` is a short, unsearchable list (the native-`<select>` replacement)
     * where a typed letter moves to an option starting with it.
     */
    variant?: SelectVariant;
    /** A leading (decorative) icon in the trigger. */
    icon?: string;
    /**
     * Suppresses value/placeholder text on single-select `button` and `static` triggers.
     * Requires `@icon` and a resolved label; ignored with a debug warning otherwise.
     * Drive `@icon` from `@value` for a selection-reactive glyph.
     */
    iconOnly?: boolean;
    /**
     * The caret icon. A bare string is used in both states; a `{ open, closed }` hash swaps on
     * open (keyed off the overlay's expanded state). Defaults to `angle-up` / `angle-down`.
     */
    caretIcon?: string | { open?: string; closed?: string };
    /** Whether the trigger shows its caret. Defaults to `true`; set `false` for an icon-only trigger. */
    showCaret?: boolean;
    /**
     * A class for the portaled overlay and the mobile modal, which styles on the root never
     * reach. Use it for a panel that needs its host's colors or stacking.
     */
    contentClass?: string;
    /**
     * How the value can be emptied:
     *
     * - `"keyboard"` (default): Backspace or Delete empties a single value from an empty query,
     *   and Backspace removes the last chip in multi-select. That matches the family this
     *   replaces, so a picker is never a place a reader can reach a value but not leave.
     * - `"button"`: the keyboard, plus a clear control that empties the whole selection. The
     *   control is a pointer affordance only (`tabindex="-1"`).
     * - `"never"`: a single value that must always be held, such as a choice with no empty state.
     *   Backspace and Delete don't empty it, and `@noneOption` asserts in development. A
     *   multi-select still removes chips.
     *
     * It never says the field is required; that is `@ariaRequired`.
     */
    clearMode?: SelectClearMode;
    /**
     * Says the field is required, on the element that takes focus. It only announces: a form can
     * still let the value be emptied, then validate it and show an error.
     */
    ariaRequired?: boolean;
    /** Fully disables the control: not focusable, cannot open, cannot mutate. */
    disabled?: boolean;
    /** Locks the value: focusable and readable, but cannot open, edit, or mutate. */
    readonly?: boolean;
    /** Whether a source error offers a retry action. Defaults to `true`. */
    retryable?: boolean;
    /**
     * Debounce the list source between re-filters: `true` uses the shared input delay, a number
     * sets the milliseconds, `false` is instant. Defaults to whether the source is server-backed
     * and its loader last answered with a promise, so a client source or a synchronous loader
     * never flashes a loading skeleton while an async one is throttled. Only a filter change
     * waits; a reveal or a reload fetches at once.
     */
    debounce?: boolean | number;
    /**
     * Minimum query length before the list searches, 2 or more. A query shorter than this —
     * including the empty query on open — shows a keep-typing hint and issues no source call
     * (no request, no skeleton). Omitted, any input searches; a minimum of 1 would be the
     * same, so it asserts.
     */
    minChars?: number;
    /** Optional server row ceiling with a filter-to-narrow hint. Uncapped by default. */
    maxLoaded?: number;
    /**
     * Omits held options from the results without reloading; held records stay reachable as chips
     * (a static list shows its strip instead).
     */
    hideSelected?: boolean;
    /**
     * Lists held records in the panel (chips in its search field, or a static list's strip) even
     * when the list can show them all. They are always listed in the mobile modal, for an async
     * source and with `@hideSelected`, where rows alone cannot show every held record.
     */
    panelChips?: boolean;
    /**
     * Hard cap on a multi-select's selection count. At the cap every unselected ordinary option
     * is disabled (navigable, with activation blocked), no create row is offered, and the limit
     * message appears. The cap never *newly* disables a selected option, so deselecting one is the
     * way back under it (an option given `disabled` stays disabled either way, though its chip remains
     * removable); action options stay enabled too, since they never become a value. Ignored
     * on a single-select. Pass `false` for no cap; numbers below `1` (including `0` and
     * negatives) and `NaN` also mean no cap but warn once per select in development.
     *
     * A value that arrives already over the cap is never trimmed: every held id still renders
     * and can still be removed, only additions are refused. The cap is checked against the value
     * read at activation time, so it assumes `@onChange` is applied synchronously and by
     * replacement; a consumer that applies it asynchronously or merges additively can still
     * exceed it. For a single choice use `@multiple={{false}}` rather than `@maximum={{1}}`.
     */
    maximum?: number | false;
    /**
     * Advisory minimum for a multi-select: it shows a "select at least N" message and exposes
     * the state, but never blocks anything. Submit-time enforcement belongs to the consuming
     * form; `@lockedValues` is the way to keep particular values.
     */
    minimum?: number;
    /**
     * Held ids of a multi-select that can't be removed, matched like any held id. Their chips show
     * a lock in place of the remove button, their rows stay selected, and "Clear all" keeps them.
     * They must be part of `@value`: the select never adds them, so the caller keeps them in its
     * value. They count toward `@maximum`. Multi-select only; a fixed single value is
     * `@readonly`.
     */
    lockedValues?: SelectEngineInit["lockedValues"];
    /**
     * Single-select only: adds a first-class "none" option to the top of the list, labeled with
     * `texts.noneLabel`. Selecting it clears the value to `null`, and the option reads as selected
     * whenever nothing else is. A search keeps it only when its label matches, ignoring case, so a
     * search that matches nothing still reaches the empty state. While nothing is held the field
     * shows its label as the value. Ignored on multi-select, where the empty state is the
     * placeholder rather than an option.
     */
    noneOption?: boolean;
    /**
     * Skips the `:footer` block even when one is passed. A recipe that forwards its caller's
     * footer passes `(not (has-block "footer"))`, since a forwarded block always counts as passed.
     * It can only remove a footer: without a `:footer` block there is none either way.
     */
    suppressFooter?: boolean;
    /**
     * The overlay's placement relative to the trigger (forwarded to the menu). A list gives the
     * preferred placement first, then the ones to try in order when it doesn't fit; a single
     * placement keeps the menu's own fallbacks. A `@menuItem` defaults to opening beside its row.
     */
    placement?: MenuOptions["placement"] | readonly MenuOptions["placement"][];
    /**
     * Makes the select an item of the dropdown menu it sits in. The trigger is drawn like the
     * menu's other items, with the caption above the value, and its list opens beside the row
     * like a submenu: the caret points that way, the arrow toward the list opens it and the one
     * back toward the row closes it (swapped in right-to-left layouts), Up and Down don't open
     * it, and they wrap around inside the open list.
     */
    menuItem?: boolean;
    /** The overlay's offset from the trigger, in pixels (forwarded to the menu). */
    offset?: MenuOptions["offset"];
    /**
     * Menus sharing this identifier close each other, so opening the select closes another open
     * menu of the group (forwarded to the menu as its group identifier). For a select inside a
     * menu that opens submenus.
     */
    menuGroupIdentifier?: MenuOptions["groupIdentifier"];
    /**
     * When the list opens by itself, besides a press and the keyboard. `"insert"` opens it once, as
     * the select first appears, with the focus ready to pick: for a select that is what its dialog
     * is for. A later change neither opens nor closes it. Ignored while the select is disabled or
     * read-only.
     */
    openOn?: SelectOpenOn;
    /** Called when the overlay opens; composed with the internal open handling. */
    onShow?: () => void;
    /** Called when the overlay closes; composed with the internal close handling. */
    onClose?: () => void;
  };
  Element: HTMLElement;
  Blocks: {
    /** Custom markup for an option and its resolved config snapshot. */
    option?: [
      /** The option the row shows, as the select resolved it. */
      option: SelectResolvedOption,
      /** Resolved core and recipe values. */
      config: SelectConfig,
    ];
    /**
     * Custom markup for the selection; yields the resolved record. On the button/static
     * triggers it is the persistent selected display. On the typeahead it is the resting (closed)
     * display only: once the menu opens the built-in input shows the editable label text instead,
     * so the block is not a live-while-editing surface.
     */
    selection?: [
      /** The held option, as the select resolved it. */
      option: SelectResolvedOption,
      /** Resolved core and recipe values. */
      config: SelectConfig,
    ];
    /**
     * Shown in place of a held selection while it resolves: in each chip, or in the single
     * trigger. Without it a plain text bar stands in.
     */
    selectionLoading?: [];
    /**
     * Custom markup for a held value that cannot be resolved (deleted, restricted or never
     * existed); yields the fallback record. Without it the built-in label is used ("Unknown record
     * (id)", or the name `@createUnresolvedRecord` gives), even when `:selection` is supplied, so
     * the state is never lost in custom markup by accident.
     */
    unresolved?: [
      /** The held option the select could not resolve. */
      option: SelectResolvedOption,
      /** Resolved core and recipe values. */
      config: SelectConfig,
    ];
    /**
     * Draws a group header of either kind; yields its record. A text header's record carries
     * its `label`; an action header's record is the one the builder's option stands for. The
     * engine supplies the row around it, and `:option` never receives it.
     */
    groupHeader?: [
      /** The header's resolved option: the action option, or one carrying the text's label. */
      option: SelectResolvedOption,
      /** Resolved core and recipe values. */
      config: SelectConfig,
      /** The group: its `key`, and `action` when the header is an action option. */
      group: SelectGroupInfo,
    ];
    /** Draws a group footer of either kind, like `<:groupHeader>`. */
    groupFooter?: [
      /** The footer's resolved option, like the header's. */
      option: SelectResolvedOption,
      /** Resolved core and recipe values. */
      config: SelectConfig,
      /** The group: its `key`, and `action` when the footer is an action option. */
      group: SelectGroupInfo,
    ];
    /**
     * One placeholder row, shown while a page of rows loads (the first load, or more rows
     * arriving at the end of the list). Repeated per row, so it should match the shape of `:option`.
     */
    skeleton?: [];
    /**
     * Consumer override for the no-results state, replacing the default "No results found". Its
     * rendered text is what the empty state announces. Yields the live dropdown state, whose
     * `query` names the search the empty result is for.
     */
    empty?: [
      /** The live dropdown state. */
      state: SelectState,
      /** Resolved core and recipe values. */
      config: SelectConfig,
    ];
    /** Content pinned between the search field and the results, outside the listbox. */
    listHeader?: [
      /** The live dropdown state. */
      state: SelectState,
      /** Resolved core and recipe values. */
      config: SelectConfig,
    ];
    /**
     * Content pinned below the option list (labels, links, action buttons). Yields the live
     * dropdown state so the content can react (e.g. a "plus N more" from `total - loadedCount`).
     */
    footer?: [
      /** The live dropdown state. */
      state: SelectState,
      /** Resolved core and recipe values. */
      config: SelectConfig,
    ];
    /**
     * Consumer override for the source-error state, replacing the default muted message + retry.
     * Yields the rejection reason and a `retry` action.
     */
    error?: [Error, () => void];
  };
}

/** Live state yielded to the `:listHeader` and `:footer` blocks. */
interface SelectState extends SelectPanelState {
  /** Dismisses the overlay (for a footer action such as "View all"). */
  close: () => void;
}

/**
 * A single- or multi-select combobox built on the headless {@link SelectEngine}. It composes the
 * sanctioned foundations — `DMenu` (overlay + mobile modal), `DAsyncContent` (loading /
 * empty / error, on either a client or a server source), `dRovingFocus` (WAI-ARIA combobox
 * keyboard), and `DSkeleton` (loading) — and wires screen-reader announcements through the
 * `a11y` service.
 *
 * The trigger style is chosen with `@variant` (default `typeahead`):
 * - `typeahead` — single-select renders the trigger as a `role="combobox"` input; multi-select
 *   renders chips alongside that input. A bare id resolves through `DAsyncContent` without
 *   flashing the id; on mobile the input moves into the modal.
 * - `button` — a button trigger with the filter input inside the panel.
 * - `static` — a short, unsearchable list whose listbox takes focus (the native-`<select>`
 *   replacement).
 *
 * Consumers pass a data source (`@options` or `@load`) and can override the label-field
 * fallback with `:option` and `:selection` blocks. Everything else — filtering, async state,
 * keyboard, ARIA, positioning, mobile — is handled. Recipes wrap this with a domain source
 * and option markup.
 */
export default class DSelect extends Component<DSelectSignature> {
  @service declare a11y: A11y;
  @service declare capabilities: CapabilitiesService;
  @service declare menu: Menu;

  interaction: InteractionCoordinator;

  host = new SelectHost({
    owner: getOwner(this),
    getA11y: () => this.a11y,
    getArgs: () => this.args,
    getPresenter: () => this.presenter,
    getMultiple: () => this.args.multiple,
    isLive: () =>
      !this.isDestroying &&
      this.interaction.isExpanded &&
      !this.interaction.isClosing,
    session: () => this.interaction.session,
    clearQuery: () => {
      this.engine.setFilter("");
      this.interaction.queryActive = false;
    },
    requestClose: () => {
      // Closing an already-closed menu would steal focus back to its trigger.
      if (this.interaction.isExpanded) {
        this.interaction.closeMenu();
      }
    },
    // The bridge needs a host-DOM anchor rather than the portaled panel.
    getElement: () => this.interaction.triggerElement,
    getListboxId: () => this.listboxId,
    isStaticModal: () =>
      this.presenter.isStatic && this.presenter.overlayIsModal,
    shouldSuppressEntryCount: () =>
      this.presenter.shouldActivateSelected ||
      this.presenter.shouldAutoActivateFirst,
  });

  engine = this.host.engine;
  feedback = this.host.feedback;
  listbox = this.host.listbox;
  announcer = this.host.announcer;

  presenter: VariantPresenter = new VariantPresenter({
    getArgs: () => this.args,
    engine: this.engine,
    shouldRenderInModal: (modalForMobile) =>
      this.menu.shouldRenderInModal(modalForMobile),
    isExpanded: () => this.interaction.isExpanded,
    activeListboxId: () => this.activeListboxId,
    usesDirectFocus: () => this.interaction.usesDirectFocus,
  });

  /** Records eligibility after render; the session latch survives later presentation changes. */
  watchSelectionStrip = modifier(() => {
    const eligible = this.presenter.selectionStripEligible;
    const session = this.interaction.session;
    const check = schedule("afterRender", () => {
      if (
        !this.isDestroying &&
        eligible &&
        this.interaction.session === session
      ) {
        this.interaction.latchSelectionStrip();
      }
    });
    return () => cancel(check);
  });

  #listboxId = `d-select-listbox-${guidFor(this)}`;

  constructor(owner: Owner, args: DSelectSignature["Args"]) {
    super(owner, args);
    assertNoRemovedTextArgs("DSelect", args);
    this.interaction = new InteractionCoordinator({
      engine: this.engine,
      presenter: this.presenter,
      announcer: this.announcer,
      capabilities: this.capabilities,
      onShow: () => this.args.onShow?.(),
      onClose: () => {
        this.listbox.forgetTypeAhead();
        this.args.onClose?.();
      },
      isMultiple: () => this.args.multiple,
      clearActive: () => this.listbox.clearCursor(),
      holdTypeAhead: (key) => this.listbox.holdTypeAhead(key),
    });
    associateDestroyableChild(this, this.host);
    associateDestroyableChild(this, this.interaction);
    if (DEBUG && args.ariaLabelledBy) {
      schedule("afterRender", () => {
        const id = this.args.ariaLabelledBy;
        warn(
          `DSelect: @ariaLabelledBy points at "${id}", which is not in the page, so the control has no name`,
          !id || !!document.getElementById(id),
          { id: "discourse.d-select.labelled-by-missing" }
        );
      });
    }
  }

  /**
   * The overlay's classes, with a `--kind-<kind>` modifier when the select has a kind, and the
   * caller's `@contentClass`.
   */
  get contentClass(): string {
    const kind = this.engine.kind;
    return [
      "d-select__content",
      kind && `--kind-${kind}`,
      this.args.contentClass,
    ]
      .filter(Boolean)
      .join(" ");
  }

  /** The preferred placement: `@placement`, or the head of an `@placement` list. */
  get placement(): MenuOptions["placement"] | undefined {
    const placement = this.#placements;
    return typeof placement === "string" ? placement : placement?.[0];
  }

  /** The tail of an `@placement` list; the menu's own fallbacks otherwise. */
  get fallbackPlacements(): readonly MenuOptions["placement"][] | undefined {
    const placement = this.#placements;
    return typeof placement === "string" ? undefined : placement?.slice(1);
  }

  /** Stable id for the hidden value read after a `@ariaLabelledBy` caption. */
  get labelledValueId(): string {
    return `${this.#listboxId}-labelled-value`;
  }

  /** The caption, followed by the held value when there is one to read. */
  get labelledByWithValue(): string | undefined {
    const caption = this.presenter.ariaLabelledBy;
    if (!caption) {
      return undefined;
    }
    return this.presenter.labelledValue
      ? `${caption} ${this.labelledValueId}`
      : caption;
  }

  /** Stable id for the panel message describing cap-disabled options. */
  get limitId(): string {
    return `${this.#listboxId}-limit`;
  }

  /** Description for every display-only trigger, merged with consumer help. */
  get triggerDescribedBy(): string | undefined {
    return this.host.describedBy(
      this.presenter.describeHeldLabels && this.engine.hasValue
        ? this.heldLabelsId
        : undefined,
      this.args.describedBy
    );
  }

  /** Stable association for the complete list of held labels. */
  get heldLabelsId(): string {
    return `${this.#listboxId}-held-labels`;
  }

  /**
   * The held values resolved once, for both the trigger chips and the held-labels description.
   * Separate lookups race: one landing re-renders the other, which aborts its own request.
   */
  @cached
  get heldSelection(): TrackedAsyncData<readonly SelectHeldRow[] | undefined> {
    return new TrackedAsyncData(this.host.resolveMulti(this.args.value));
  }

  /** The listbox id, wiring `aria-controls`/`aria-activedescendant`. */
  get listboxId(): string {
    return this.#listboxId;
  }

  /**
   * The listbox id to advertise on the combobox controls (`aria-controls`/`aria-owns`), or
   * `undefined` while no listbox is rendered (below `@minChars`, or with no options), so no
   * control points at an element that isn't there. The listbox element itself always uses
   * {@link listboxId}.
   */
  get activeListboxId(): string | undefined {
    return this.interaction.listboxElement ? this.listboxId : undefined;
  }

  get panelInputId(): string {
    return `${this.listboxId}-input`;
  }

  /**
   * Stable id for the resting selection markup, so the combobox can point at it.
   *
   * A `:selection` block moves the selected label out of the input and into a sibling span,
   * leaving the input's value empty until it takes focus. Without this association the control
   * would read as an empty combobox while the eye sees a selection.
   */
  get selectionId() {
    return `d-select-selection-${guidFor(this)}`;
  }

  /**
   * `@placement`, or for a menu item without one, beside its row on the side the text reads
   * toward. The menu doesn't mirror placements in right-to-left layouts, so this does.
   */
  get #placements():
    | MenuOptions["placement"]
    | readonly MenuOptions["placement"][]
    | undefined {
    if (this.args.placement || !this.args.menuItem) {
      return this.args.placement;
    }
    return document.documentElement.classList.contains("rtl")
      ? ["left-start", "left-end", "right-start", "right-end"]
      : ["right-start", "right-end", "left-start", "left-end"];
  }

  /**
   * Catches a bare `disabled` attribute, which does nothing here and fails silently: the trigger
   * root is a `div`, so the attribute is inert, and the control renders fully interactive while
   * looking correctly configured. Native form controls take the attribute, so reaching for it is
   * the obvious mistake.
   *
   * The attribute is not read and honoured instead: `...attributes` are not visible to the
   * component, so doing that means inspecting the DOM after render and mirroring it into tracked
   * state — a second source of truth for a state the component already owns.
   */
  @action
  assertDisabledIsAnArg(element: HTMLElement): void {
    assert(
      "DSelect: `disabled` is an argument, not an attribute — write `@disabled` instead. " +
        "The trigger is a `div`, so a bare `disabled` attribute is inert and the control stays " +
        "interactive.",
      !element.hasAttribute("disabled") ||
        this.args.disabled != null ||
        this.presenter.isDisabled
    );
  }

  /**
   * Returns strip focus to the connected query, or the static modal's options, or, with no
   * option to take it, the focusable container around the panel.
   */
  @action
  focusAfterStrip(): void {
    if (this.interaction.filterInput?.isConnected) {
      this.interaction.focusInput();
      return;
    }
    // Runs while the removed chip still holds focus, so its panel is found from there.
    const panel = document.activeElement?.closest(".d-select__panel");
    if (!this.listbox.focusFirstOption()) {
      panel?.parentElement?.closest<HTMLElement>("[tabindex]")?.focus();
    }
  }

  <template>
    <DMenu
      aria-busy={{if this.engine.pending "true"}}
      aria-controls={{this.presenter.triggerRootControls}}
      aria-describedby={{unless
        this.presenter.isDesktopTypeahead
        this.triggerDescribedBy
      }}
      aria-disabled={{this.presenter.triggerRootDisabled}}
      aria-haspopup={{this.presenter.triggerRootHasPopup}}
      aria-invalid={{unless
        this.presenter.isDesktopTypeahead
        (if @invalid "true")
      }}
      aria-label={{this.presenter.triggerRootLabel}}
      aria-labelledby={{if
        this.presenter.triggerTakesFocus
        this.labelledByWithValue
      }}
      aria-readonly={{this.presenter.triggerRootReadonly}}
      aria-required={{unless
        this.presenter.isDesktopTypeahead
        (if this.engine.ariaRequired "true")
      }}
      {{! TODO (select-kit-replacement-cleanup): Retain legacy root classes during rollout. }}
      class={{dConcatClass "d-select" this.engine.legacyKinds}}
      data-select-id={{this.listboxId}}
      data-selection-removal={{this.presenter.selectionRemovalSurface}}
      data-unresolved={{if this.presenter.hasUnresolvedSelection "true"}}
      {{! Desktop typeahead owns the field id on its input; every other surface needs it on
        the root because no trigger input renders there. }}
      id={{unless this.presenter.isDesktopTypeahead @id}}
      role={{this.presenter.triggerRootRole}}
      tabindex={{this.presenter.triggerRootTabIndex}}
      ...attributes
      {{! The d-select__content class floors the overlay min-width in CSS: matchTriggerWidth pins
        it to the trigger, which is unusably narrow for a compact icon-only trigger, and the
        min-width floor overrides that (it also gives the windowed option list a real width).
        The kind modifier lets a recipe or theme style its portaled overlay. }}
      @ariaLabel={{this.presenter.ariaLabelText}}
      @ariaLabelledBy={{this.presenter.ariaLabelledBy}}
      @contentClass={{this.contentClass}}
      @contentRole={{this.presenter.panelContentRole}}
      {{! DMenu vetoes its own trigger open while locked, reactively. Keyboard/edit open + all
        mutate paths are gated separately in this component (they are not DMenu listeners). }}
      @disabled={{this.presenter.isLocked}}
      @fallbackPlacements={{this.fallbackPlacements}}
      @focusTarget={{this.interaction.focusTarget}}
      @groupIdentifier={{@menuGroupIdentifier}}
      @identifier={{@identifier}}
      {{! The panel is portaled away from the trigger, so Tab follows the portal's place in the
        document instead of the field's. Both directions need it, for different variants: the
        panel-searchable trigger keeps its controller INSIDE the panel, so Tab out of it must
        continue from the trigger; every variant can render a control in the panel (a footer block,
        the error state's retry), which nothing would otherwise lead into. Containment is the
        wrong tool for either — the desktop panel is a non-modal dialog, dismissed by clicking
        outside, so Tab is meant to leave it.

        Ungated: a panel with nothing focusable in it is unaffected in both directions, so a
        plain list still lets Tab pass over the widget and is still read with the arrow keys.
        Inert on mobile, where the overlay is a DModal that owns its own containment. }}
      @inlineTabOrder={{true}}
      @matchTriggerWidth={{true}}
      @modalForMobile={{true}}
      @offset={{@offset}}
      @onClose={{this.interaction.handleClose}}
      {{! The overlay is sized by its positioning, which lands after the windowed list has
        already measured itself against an unsized overlay. }}
      @onPositioned={{this.listbox.remeasureListbox}}
      @onRegisterApi={{this.interaction.registerMenu}}
      @onShow={{this.interaction.handleShow}}
      @placement={{this.placement}}
      @trapTab={{false}}
      @triggerClass={{this.presenter.triggerClass}}
      {{! Desktop typeahead puts ARIA and keyboard behavior on its input; other surfaces use
        the root. }}
      @triggerComponent={{dElement "div"}}
      {{! Typeahead: keep DMenu's default click-to-open (the whole trigger root opens the
        overlay) but disable close-on-click so clicking the already-open trigger/input does
        not toggle it shut, and focus the input on open. Resetting the query is not scoped
        here — every variant clears on close, inside the interaction coordinator's close
        handler. }}
      @untriggers={{if
        this.presenter.isTypeahead
        this.interaction.emptyTriggers
      }}
      {{this.host.selectionHooks}}
      {{on "keydown" this.interaction.handleControllerKeydown capture=true}}
      {{on "keydown" this.interaction.handleTriggerRootKeydown}}
      {{on "focusout" this.interaction.handleTriggerRootFocusOut}}
      {{! eslint-disable-next-line ember/template-no-pointer-down-event-binding }}
      {{on "mousedown" this.interaction.preventTriggerBlur}}
      {{didInsert this.interaction.registerStaticController}}
      {{didUpdate
        this.interaction.registerStaticController
        this.presenter.overlayIsModal
      }}
      {{didInsert this.assertDisabledIsAnArg}}
      {{didInsert this.interaction.openOnInsert @openOn}}
    >
      <:trigger as |menuArgs|>
        {{! Resolve the raw @value (stable identity) rather than engine.value, so this
          async context does not churn each render; a content-only skeleton shows while
          it resolves, so a bare id never flashes. }}
        <TriggerFrame
          @caption={{this.presenter.caption}}
          @captionId={{this.presenter.captionId}}
          @captionIsName={{this.presenter.captionIsName}}
          @caret={{this.presenter.caretIcon}}
          @clearLabel={{this.presenter.clearLabel}}
          @icon={{this.presenter.icon}}
          @onClear={{this.interaction.handleClear}}
          @onLabelActivate={{this.interaction.focusFromLabel}}
          @pending={{this.engine.pending}}
          @showCaret={{this.presenter.showCaret}}
          @showClear={{this.presenter.showClear}}
        >
          {{#if @multiple}}
            <MultiChips
              @ariaOwns={{true}}
              @closeMenu={{menuArgs.close}}
              @composeDescribedBy={{this.host.describedBy}}
              @describedBy={{this.triggerDescribedBy}}
              @editing={{this.interaction.queryActive}}
              @engine={{this.engine}}
              @expanded={{menuArgs.expanded}}
              @fieldRendersInput={{this.presenter.fieldRendersInput}}
              @focusChip={{this.interaction.focusChip}}
              @focusInput={{this.interaction.focusInput}}
              @hasSelectionBlock={{has-block "selection"}}
              @hasSelectionLoadingBlock={{has-block "selectionLoading"}}
              @hasUnresolvedBlock={{has-block "unresolved"}}
              @id={{@id}}
              @invalid={{@invalid}}
              @label={{this.presenter.selectionLabel}}
              @labelledBy={{this.labelledByWithValue}}
              @listboxId={{this.activeListboxId}}
              @onBlur={{this.interaction.handleTriggerBlur}}
              @onChipFocus={{this.listbox.clearCursor}}
              @onEdit={{this.interaction.beginQuery}}
              @onInputKeydown={{this.interaction.handleInputKeydown}}
              @onPaste={{this.host.handlePaste}}
              @onRegisterChipRoving={{this.interaction.registerChipRoving}}
              @pending={{this.engine.pending}}
              @placeholder={{this.presenter.queryPlaceholder}}
              @presenter={{this.presenter}}
              @registerInput={{this.interaction.registerTriggerInput}}
              @selection={{this.heldSelection}}
              @shouldCorrectKeyboardOcclusion={{this.interaction.shouldCorrectKeyboardOcclusion}}
              @shouldSelectOnFocus={{this.interaction.shouldSelectOnFocus}}
              @showMenu={{menuArgs.show}}
              @summarizeWhileExpanded={{and
                (not this.presenter.isTypeahead)
                this.presenter.panelListsSelection
              }}
              @triggerChipsInteractive={{this.presenter.triggerChipsInteractive}}
              @value={{@value}}
            >
              <:selection as |option|>
                {{~yield option this.engine.config to="selection"~}}
              </:selection>
              <:selectionLoading>
                {{~yield to="selectionLoading"~}}
              </:selectionLoading>
              <:unresolved as |option|>
                {{~yield option this.engine.config to="unresolved"~}}
              </:unresolved>
            </MultiChips>
          {{else}}
            <SingleTriggerDisplay
              @closeMenu={{menuArgs.close}}
              @composeDescribedBy={{this.host.describedBy}}
              @describedBy={{@describedBy}}
              @editing={{this.interaction.queryActive}}
              @engine={{this.engine}}
              @expanded={{menuArgs.expanded}}
              @hasSelectionBlock={{has-block "selection"}}
              @hasSelectionLoadingBlock={{has-block "selectionLoading"}}
              @hasUnresolvedBlock={{has-block "unresolved"}}
              @id={{@id}}
              @invalid={{@invalid}}
              @listboxId={{this.activeListboxId}}
              @onBlur={{this.interaction.handleTriggerBlur}}
              @onEdit={{this.interaction.beginQuery}}
              @onFocus={{this.interaction.handleTriggerFocus}}
              @onInputKeydown={{this.interaction.handleInputKeydown}}
              @onPaste={{this.host.handlePaste}}
              @pending={{this.engine.pending}}
              @placeholder={{this.presenter.triggerPlaceholder}}
              @presenter={{this.presenter}}
              @registerInput={{this.interaction.registerTriggerInput}}
              @resolveSelection={{this.host.resolveSingle}}
              @selectionId={{this.selectionId}}
              @shouldCorrectKeyboardOcclusion={{this.interaction.shouldCorrectKeyboardOcclusion}}
              @shouldSelectOnFocus={{this.interaction.shouldSelectOnFocus}}
              @showMenu={{menuArgs.show}}
              @triggerFocused={{this.interaction.triggerFocused}}
              @value={{@value}}
            >
              <:selection as |option|>
                {{~yield option this.engine.config to="selection"~}}
              </:selection>
              <:selectionLoading>
                {{~yield to="selectionLoading"~}}
              </:selectionLoading>
              <:unresolved as |option|>
                {{~yield option this.engine.config to="unresolved"~}}
              </:unresolved>
            </SingleTriggerDisplay>
          {{/if}}
        </TriggerFrame>
      </:trigger>

      <:content as |menuArgs|>
        <div
          class="d-select__panel"
          data-select-id={{this.listboxId}}
          {{on "focusout" this.interaction.handlePanelFocusOut}}
          {{this.watchSelectionStrip}}
          {{this.host.watchLoadContext}}
          {{didInsert
            this.feedback.trackLoadFeedback
            this.engine.serverPending
            this.engine.serverQueryPending
          }}
          {{didUpdate
            this.feedback.trackLoadFeedback
            this.engine.serverPending
            this.engine.serverQueryPending
          }}
          {{willDestroy this.feedback.releaseLoadFeedback}}
        >
          <SelectPanel
            @announcer={{this.announcer}}
            @body={{WindowedOptionList}}
            @engine={{this.engine}}
            @feedback={{this.feedback}}
            @filterInput={{this.interaction.filterInput}}
            @focusFallback={{this.focusAfterStrip}}
            @focusStrip={{this.interaction.focusStrip}}
            @hasEmptyBlock={{has-block "empty"}}
            @hasErrorBlock={{has-block "error"}}
            @hasFooterBlock={{and (has-block "footer") (not @suppressFooter)}}
            @hasGroupFooterBlock={{has-block "groupFooter"}}
            @hasGroupHeaderBlock={{has-block "groupHeader"}}
            @hasListHeaderBlock={{has-block "listHeader"}}
            @hasOptionBlock={{has-block "option"}}
            @hasSelectionBlock={{has-block "selection"}}
            @hasSkeletonBlock={{has-block "skeleton"}}
            @hasUnresolvedBlock={{has-block "unresolved"}}
            @hintRole="status"
            @label={{this.presenter.ariaLabelText}}
            @labelledBy={{this.presenter.ariaLabelledBy}}
            @limitId={{this.limitId}}
            @limitMessage={{unless
              this.engine.belowMinChars
              this.presenter.limitMessage
            }}
            @listbox={{this.listbox}}
            @listboxId={{this.listboxId}}
            @loadListContent={{this.host.loadListContent}}
            @locked={{this.presenter.isLocked}}
            @multiple={{@multiple}}
            @onOptionMousedown={{this.interaction.preventPointerBlur}}
            @onRegisterListbox={{this.interaction.registerListbox}}
            @onRegisterStripRoving={{this.interaction.registerStripRoving}}
            @onStripResize={{this.listbox.remeasureListbox}}
            @presenter={{this.presenter}}
            @renderOptions={{true}}
            @resolveSelection={{this.host.resolveMulti}}
            @returnToInput={{if
              this.presenter.isDesktopTypeahead
              this.interaction.focusInput
            }}
            @showSelectionStrip={{this.interaction.showSelectionStrip}}
            @state={{hash
              filter=this.engine.filter
              query=this.host.query
              pending=this.engine.serverPending
              showingSkeleton=this.feedback.showingSkeleton
              value=this.engine.value
              hasValue=this.engine.hasValue
              total=this.engine.total
              loadedCount=this.engine.loadedCount
              maximum=this.engine.maximum
              minimum=this.engine.minimum
              atMaximum=this.engine.atMaximum
              belowMinimum=this.engine.belowMinimum
              remaining=this.engine.remaining
              close=menuArgs.close
            }}
            @value={{@value}}
          >
            <:field>
              {{#if
                (or
                  this.presenter.isPanelSearchable
                  this.presenter.isMobileTypeahead
                )
              }}
                {{#if (and @multiple this.presenter.panelListsSelection)}}
                  <MultiChips
                    @ariaOwns={{false}}
                    @closeMenu={{menuArgs.close}}
                    @composeDescribedBy={{this.host.describedBy}}
                    @describedBy={{@describedBy}}
                    @editing={{true}}
                    @engine={{this.engine}}
                    @expanded={{true}}
                    @fieldRendersInput={{true}}
                    @focusChip={{this.interaction.focusChip}}
                    @focusInput={{this.interaction.focusInput}}
                    @hasSelectionBlock={{has-block "selection"}}
                    @hasSelectionLoadingBlock={{has-block "selectionLoading"}}
                    @hasUnresolvedBlock={{has-block "unresolved"}}
                    @id={{this.panelInputId}}
                    @invalid={{@invalid}}
                    @label={{this.presenter.ariaLabelText}}
                    @labelledBy={{this.presenter.ariaLabelledBy}}
                    @listboxId={{this.activeListboxId}}
                    @onChipFocus={{this.listbox.clearCursor}}
                    @onEscape={{this.interaction.escapePanel}}
                    @onInputKeydown={{this.interaction.handleInputKeydown}}
                    @onPaste={{this.host.handlePaste}}
                    @onRegisterChipRoving={{this.interaction.registerChipRoving}}
                    @onResize={{this.listbox.remeasureListbox}}
                    @pending={{this.engine.pending}}
                    @placeholder={{this.presenter.panelPlaceholder}}
                    @presenter={{this.presenter}}
                    @queryDisplay="always"
                    @registerInput={{this.interaction.captureFilter}}
                    @roleMode="search"
                    @searchIcon={{this.engine.config.searchIcon}}
                    @selection={{this.heldSelection}}
                    @shouldCorrectKeyboardOcclusion={{this.interaction.shouldCorrectKeyboardOcclusion}}
                    @showMenu={{menuArgs.show}}
                    @tabPassthrough={{true}}
                    @triggerChipsInteractive={{true}}
                    @value={{@value}}
                  >
                    <:selection as |option|>
                      {{~yield option this.engine.config to="selection"~}}
                    </:selection>
                    <:unresolved as |option|>
                      {{~yield option this.engine.config to="unresolved"~}}
                    </:unresolved>
                    <:selectionLoading>
                      {{~yield to="selectionLoading"~}}
                    </:selectionLoading>
                  </MultiChips>
                {{else}}
                  <div
                    class={{dConcatClass
                      "d-select__search"
                      (if this.engine.config.searchIcon "--with-icon")
                    }}
                  >
                    <ComboboxQueryInput
                      aria-invalid={{if @invalid "true"}}
                      class="d-select__filter"
                      id={{this.panelInputId}}
                      @describedBy={{@describedBy}}
                      @disabled={{this.presenter.isDisabled}}
                      @engine={{this.engine}}
                      @expanded={{true}}
                      @label={{this.presenter.ariaLabelText}}
                      @labelledBy={{this.presenter.ariaLabelledBy}}
                      @listboxId={{this.activeListboxId}}
                      @onRequestClose={{menuArgs.close}}
                      @placeholder={{this.presenter.searchPlaceholderText}}
                      @queryDisplay="always"
                      @readonly={{this.presenter.isReadonly}}
                      @registerInput={{this.interaction.captureFilter}}
                      @roleMode="search"
                      @tabPassthrough={{true}}
                      {{on "paste" this.host.handlePaste}}
                      {{keepAboveKeyboard
                        this.interaction.shouldCorrectKeyboardOcclusion
                      }}
                      {{on
                        "keydown"
                        this.interaction.handleInputKeydown
                        capture=true
                      }}
                    />
                    {{#if this.engine.config.searchIcon}}
                      {{dIcon
                        this.engine.config.searchIcon
                        class="d-select__search-icon"
                      }}
                    {{/if}}
                  </div>
                {{/if}}
              {{/if}}
            </:field>
            <:option as |option config|>
              {{~yield option config to="option"~}}
            </:option>
            <:groupHeader as |option config group|>
              {{~yield option config group to="groupHeader"~}}
            </:groupHeader>
            <:groupFooter as |option config group|>
              {{~yield option config group to="groupFooter"~}}
            </:groupFooter>
            <:skeleton>
              {{~yield to="skeleton"~}}
            </:skeleton>
            <:selection as |option config|>
              {{~yield option config to="selection"~}}
            </:selection>
            <:unresolved as |option config|>
              {{~yield option config to="unresolved"~}}
            </:unresolved>
            <:empty as |state config|>
              {{~yield state config to="empty"~}}
            </:empty>
            <:error as |error retry|>
              {{~yield error retry to="error"~}}
            </:error>
            <:listHeader as |state config|>
              {{yield state config to="listHeader"}}
            </:listHeader>
            <:footer as |state config|>
              {{~yield state config to="footer"~}}
            </:footer>
          </SelectPanel>
        </div>
      </:content>
    </DMenu>
    {{#if (and this.presenter.ariaLabelledBy this.presenter.labelledValue)}}
      <span hidden id={{this.labelledValueId}}>
        {{~this.presenter.labelledValue~}}
      </span>
    {{/if}}
    {{#if this.presenter.describeHeldLabels}}
      {{#if this.engine.hasValue}}
        <DAsyncContent @asyncData={{this.heldSelection}}>
          <:content as |chips|>
            <ul class="sr-only" id={{this.heldLabelsId}}>
              {{#each chips key="key" as |chip|}}
                <li>{{this.engine.getSelectionLabel chip.record}}</li>
              {{/each}}
            </ul>
          </:content>
        </DAsyncContent>
      {{/if}}
    {{/if}}
  </template>
}
