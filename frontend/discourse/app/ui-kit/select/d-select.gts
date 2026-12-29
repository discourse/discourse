import Component from "@glimmer/component";
import { DEBUG } from "@glimmer/env";
import { assert, warn } from "@ember/debug";
import { associateDestroyableChild } from "@ember/destroyable";
import { action } from "@ember/object";
import { guidFor } from "@ember/object/internals";
import Owner from "@ember/owner";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import didUpdate from "@ember/render-modifiers/modifiers/did-update";
import willDestroy from "@ember/render-modifiers/modifiers/will-destroy";
import { cancel, schedule } from "@ember/runloop";
import { service } from "@ember/service";
import DMenu from "discourse/float-kit/components/d-menu";
import type { MenuOptions } from "discourse/float-kit/lib/constants";
import type Menu from "discourse/float-kit/services/menu";
import helperFn from "discourse/helpers/helper-fn";
import type A11y from "discourse/services/a11y";
import type { CapabilitiesService } from "discourse/services/capabilities";
import DAsyncContent from "discourse/ui-kit/d-async-content";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dElement from "discourse/ui-kit/helpers/d-element";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import DSelectInteraction, {
  type SelectOpenOn,
} from "discourse/ui-kit/select/-internals/coordinators/d-select/interaction";
import PopupWidth from "discourse/ui-kit/select/-internals/coordinators/d-select/popup-width";
import DSelectPresenter, {
  type SelectVariant,
} from "discourse/ui-kit/select/-internals/coordinators/d-select/presenter";
import SelectHost, {
  type SelectHostArgs,
} from "discourse/ui-kit/select/-internals/coordinators/select-host";
import type { SelectConfig } from "discourse/ui-kit/select/-internals/engine/types";
import easePanelHeight from "discourse/ui-kit/select/-internals/modifiers/ease-panel-height";
import keepAboveKeyboard from "discourse/ui-kit/select/-internals/modifiers/keep-above-keyboard";
import ComboboxQueryInput from "discourse/ui-kit/select/-internals/parts/combobox-query-input";
import SingleTriggerDisplay from "discourse/ui-kit/select/-internals/parts/d-select/single-trigger-display";
import MultiChips from "discourse/ui-kit/select/-internals/parts/multi-chips";
import SelectPanel, {
  type SelectPanelState,
} from "discourse/ui-kit/select/-internals/parts/select-panel";
import TriggerFrame from "discourse/ui-kit/select/-internals/parts/trigger-frame";
import type {
  SelectClearMode,
  SelectCoreTexts,
  SelectEngineInit,
  SelectGroupInfo,
  SelectKindTexts,
  SelectMarkerIcon,
  SelectResolvedOption,
  SelectTextWrapper,
  SelectValue,
} from "discourse/ui-kit/select/select-engine";

export type { SelectVariant } from "discourse/ui-kit/select/-internals/coordinators/d-select/presenter";

export type { SelectPasteContext } from "discourse/ui-kit/select/-internals/coordinators/select-host";

/** DSelect's arguments and blocks, which recipes reuse for the ones they forward. */
export interface DSelectSignature {
  /** The select's arguments. */
  Args: {
    /**
     * The held id, or an array of ids when `@multiple`. The parent owns it and applies `@onChange`.
     */
    value?: SelectValue;
    /** Holds several values. Defaults to `false`. */
    multiple?: boolean;
    /**
     * Maximum chips displayed in a multi trigger. Zero shows only the held count;
     * positive values show the first N chips and a +K badge. Removal moves to the panel.
     */
    maxVisibleChips?: number;
    /**
     * Parses text pasted into a multi-select into a batch of records or options. A synchronous
     * nullish result leaves native paste alone; a promise always prevents it. The pickable ones
     * are added. Only a paste into an empty search is parsed. A promise runs as an update: newer
     * selection intent or an edit of the search cancels it, and a changed `@loadContext` drops its
     * answer.
     */
    parsePaste?: SelectHostArgs["parsePaste"];
    /** The select's recipe or family. Can't change once the select is created. */
    kind?: string;
    /**
     * Declares recipe config keys and their live base values. Requires `@kind`; core keys are
     * reserved. The keys can't change once the select is created; their values can.
     */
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
     * `SelectKindTexts`). Requires `@kind`; the recipe's own keys can't change once
     * the select is created.
     */
    kindTexts?: SelectKindTexts;
    /**
     * A recipe's final say over a text, run once on the result of every layer. Requires `@kind`.
     * The keys can't change once the select is created, and texts that name a control can't be
     * wrapped.
     */
    kindTextWrappers?: Readonly<Record<string, SelectTextWrapper | undefined>>;
    /** The call-site name used for extension and menu identity. Can't change once the select is created. */
    identifier?: string;
    /** A recipe's own data, passed to extensions as `context.kindContext`. */
    kindContext?: object;
    /**
     * The call site's data, passed to extensions as `context.instanceContext`. A recipe
     * forwards the one it was given.
     */
    instanceContext?: object;
    /**
     * What the user chooses among: records as they are, or records wrapped with `selectOption`
     * for settings, or a function of the resolved config returning them. Settings are named
     * arguments, never a hash here.
     */
    options?: SelectEngineInit["options"];
    /**
     * Loads options for a query. See `SelectEngineInit`. A select can't gain or lose it once
     * created. A new loader answers the next query; to ask again at once, change `@loadContext`.
     */
    load?: SelectEngineInit["load"];
    /**
     * Loader inputs, compared by own keys to reload the list: arrays by their elements, other
     * values by identity.
     */
    loadContext?: SelectEngineInit["loadContext"];
    /**
     * The record field, or a predicate, a client list filters by. See `SelectEngineInit`.
     */
    filterBy?: SelectEngineInit["filterBy"];
    /** Record field holding each option's value. Defaults to `id`. Can't change once the select is created. */
    valueField?: string;
    /**
     * Maps an id to the key that decides identity, such as a lowercasing one for usernames. Ids
     * match exactly without it. Can't change once the select is created.
     */
    normalizeKey?: SelectEngineInit["normalizeKey"];
    /** Record field holding each option's label. Defaults to `name`. */
    labelField?: string;
    /**
     * Record field holding each option's icon name. Without it, an option has an icon only when
     * given one.
     */
    iconField?: string;
    /**
     * Record field holding each option's description. Without it, an option has a description only
     * when given one.
     */
    descriptionField?: string;
    /** Records already resolved for the ids in `@value`. See `SelectEngineInit`. */
    valueRecords?: SelectEngineInit["valueRecords"];
    /**
     * Resolves one held id no source lists. See `SelectEngineInit`. A new one is asked only about
     * ids without an answer yet.
     */
    resolveValue?: SelectEngineInit["resolveValue"];
    /**
     * Resolves several held ids in one call. See `SelectEngineInit`. A new one is asked only about
     * ids without an answer yet.
     */
    resolveValues?: SelectEngineInit["resolveValues"];
    /** Offers the typed text as a new option. See `SelectEngineInit`. */
    allowCreate?: SelectEngineInit["allowCreate"];
    /** Builds the record for a created option. See `SelectEngineInit`. */
    createOption?: SelectEngineInit["createOption"];
    /**
     * Builds the fallback record for a held id nothing resolved. See `SelectEngineInit`.
     */
    createUnresolvedRecord?: SelectEngineInit["createUnresolvedRecord"];
    /**
     * Options listed before the source's, or after every option with `position: "end"`; never
     * filtered by the query or seen by content steps.
     */
    extraOptions?: SelectEngineInit["extraOptions"];
    /**
     * Groups the options: a field name or `(record, config) => key`. A group with no header
     * gets a line above it, unless `@groupDividers` is false. A `@load` source
     * groups consecutive options, so pages only append. Recomputed after filtering, so an empty
     * group draws nothing.
     */
    groupBy?: SelectEngineInit["groupBy"];
    /**
     * Whether a group without a header gets a line above it. Defaults to true. Pass false when
     * groups only place footers and the list should read as one.
     */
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
     * Id of a visible caption that names the control, for a field whose caption is already on the
     * page. It replaces `texts.ariaLabel` on every part of the control, and the held value, or the
     * count of a compact multiple select, is read after it. An enabled static trigger that shows
     * its value as text reads it from its contents instead.
     */
    ariaLabelledBy?: string;
    /**
     * Goes on the query input of a desktop `typeahead` and on the trigger root otherwise. Only the
     * typeahead input can take a `<label for>`; elsewhere name the control with `@ariaLabelledBy`.
     */
    id?: string;
    /** Description ids for the combobox element, merged with the component's own. */
    describedBy?: string;
    /** Marks the control invalid (`aria-invalid`), for a form that owns the validation. */
    invalid?: boolean;
    /**
     * How many placeholder rows the loading skeleton shows before anything has loaded, such as
     * the most results a search returns. A reload always mirrors the rows it replaces, so the
     * panel keeps its size.
     */
    skeletonCount?: number;
    /**
     * Shows a status line, with a spinner, above the loading skeleton, for a source slow enough
     * to need it. Its wording is `texts.loadingLabel`. Off by default.
     */
    loadingStatus?: boolean;
    /**
     * The marker of the held options: an icon shown on held options, or a pair,
     * `{ selected, unselected }`, that shows `selected` on held options and `unselected` on the
     * others. A single select shows a check by default, with room for it only while it holds a
     * value or its none option, and `false` leaves it without a marker. A multi-select draws a
     * checkbox by default, and `false` asserts there. Extensions can set it with a `markerIcon` config step.
     */
    markerIcon?: SelectMarkerIcon | false | null;
    /**
     * The trigger style. `"typeahead"` (default) makes the trigger itself a
     * `role="combobox"` input; `"button"` keeps a button trigger with the filter in the
     * panel; `"static"` is a short, unsearchable list (the native-`<select>` replacement)
     * where a typed letter moves to an option starting with it. Can't change once the select is
     * created.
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
     * The caret icon. A bare string is used in both states. A `{ open, closed }` hash that names
     * one glyph pointing two ways, such as `angle-right` and `angle-down`, keeps the closed glyph
     * and turns it while open; any other pair swaps glyphs on open. Defaults to `angle-up` /
     * `angle-down`.
     */
    caretIcon?: string | { open?: string; closed?: string };
    /**
     * Whether the trigger shows its caret. Defaults to `true`; set `false` for an icon-only
     * trigger.
     */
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
     * - `"button"`: the keyboard, plus a clear control that empties the selection, except
     *   `@lockedValues`. The
     *   control is a pointer affordance only (`tabindex="-1"`).
     * - `"never"`: a single value that must always be held, such as a choice with no empty state.
     *   Neither Backspace and Delete nor `clear()` and `deselect()` from code empty it, and
     *   `@noneOption` asserts in development. A multi-select still removes chips.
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
    /** Whether a source error offers a retry action. Defaults to `true`. */
    retryable?: boolean;
    /**
     * Debounce a server source between re-filters: `true` uses the shared input delay, a number
     * sets the milliseconds, `false` is instant. Defaults to whether the loader last answered
     * with a promise, so a synchronous loader never flashes a loading skeleton while an async one
     * is throttled. Only a filter change waits; a reveal, a reload or a cleared search fetches at
     * once. A client `@options` list always filters at once, so it asserts there.
     */
    debounce?: boolean | number;
    /**
     * Minimum query length before the list searches, a whole number of 2 or more. A query shorter
     * than this — including the empty query on open — shows a keep-typing hint and issues no
     * source call (no request, no skeleton). Omitted, any input searches; a minimum of 1 would be
     * the same, so it asserts. A static select has no search field, so it asserts there too.
     */
    minChars?: number;
    /**
     * Caps the server options the list shows, with a hint to narrow the search. The loader is not
     * told it, so a page can bring more rows than are shown; the extra rows are kept, and
     * changing the cap needs no request. A whole number of 1 or more; uncapped by default.
     */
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
     * Caps a multi-select's held count. At the cap, unselected options are disabled, no create
     * row shows, and the limit message appears. A value already over the cap is kept and can be
     * removed. `false` or a number below 1 means no cap (below 1 warns in development).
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
     * value. They count toward `@maximum`. Multi-select only.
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
     * The menu reads it once, when the select is created.
     */
    placement?: MenuOptions["placement"] | readonly MenuOptions["placement"][];
    /**
     * Makes the select an item of the dropdown menu it sits in. The trigger is drawn like the
     * menu's other items, with the caption above the value, and its list opens beside the row
     * like a submenu: the caret points that way, the arrow toward the list opens it and the one
     * back toward the row closes it (swapped in right-to-left layouts), Up and Down don't open
     * it, and they wrap around inside the open list. Where the list opens is read once, when the
     * select is created; the rest follows changes.
     */
    menuItem?: boolean;
    /**
     * The overlay's offset from the trigger, in pixels (forwarded to the menu, which
     * reads it once, when the select is created).
     */
    offset?: MenuOptions["offset"];
    /**
     * Menus sharing this identifier close each other, so opening the select closes another open
     * menu of the group (forwarded to the menu as its group identifier). For a select inside a
     * menu that opens submenus. The menu reads it once, when the select is created.
     */
    menuGroupIdentifier?: MenuOptions["groupIdentifier"];
    /**
     * When the list opens by itself, besides a press and the keyboard. `"insert"` opens it once, as
     * the select first appears, with the focus ready to pick: for a select that is what its dialog
     * is for. Read once, when the select is created: a later change neither opens nor closes it.
     * Ignored while the select is disabled or read-only.
     */
    openOn?: SelectOpenOn;
    /** Called when the overlay opens; composed with the internal open handling. */
    onShow?: () => void;
    /** Called when the overlay closes; composed with the internal close handling. */
    onClose?: () => void;
  };
  /** The trigger root, which carries the `d-select` class. */
  Element: HTMLElement;
  /** The select's blocks. */
  Blocks: {
    /** Custom markup for an option and its resolved config snapshot. */
    option?: [
      /** The option the row shows, as the select resolved it. */
      option: SelectResolvedOption,
      /** Resolved core and recipe values. */
      config: SelectConfig,
    ];
    /**
     * Custom markup for the selection; yields the resolved option. On the button and static
     * triggers it is the selected display. On a desktop typeahead it is the resting display;
     * focusing the input shows the editable label instead.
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
     * existed); yields the resolved option. Without it the built-in label is used ("Unknown item
     * (id)", or the name `@createUnresolvedRecord` gives), even when `:selection` is supplied, so
     * the state is never lost in custom markup by accident. A desktop single typeahead draws it
     * only together with `:selection`; otherwise its input shows the built-in label.
     */
    unresolved?: [
      /** The held option the select could not resolve. */
      option: SelectResolvedOption,
      /** Resolved core and recipe values. */
      config: SelectConfig,
    ];
    /**
     * Draws a group header of either kind; yields its resolved option. A text header's option
     * carries its `label`; an action header's is the builder's option. The
     * engine supplies the row around it, and `:option` never receives it.
     */
    groupHeader?: [
      /** The header's resolved option: the action option, or one carrying the text's label. */
      option: SelectResolvedOption,
      /** Resolved core and recipe values. */
      config: SelectConfig,
      /** The group, identified by its `key`. */
      group: SelectGroupInfo,
    ];
    /** Draws a group footer of either kind, like `<:groupHeader>`. */
    groupFooter?: [
      /** The footer's resolved option, like the header's. */
      option: SelectResolvedOption,
      /** Resolved core and recipe values. */
      config: SelectConfig,
      /** The group, identified by its `key`. */
      group: SelectGroupInfo,
    ];
    /**
     * One placeholder row, shown while a page of rows loads (the first load, or more rows arriving
     * at the end of the list). Repeated per row, so it should match the shape of `:option`.
     */
    skeleton?: [];
    /**
     * Consumer override for the no-results state, replacing the default "No results found". Its
     * rendered text is what the empty state announces. Yields the live dropdown state, whose
     * `appliedFilter` names the search the empty result is for.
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
 * A single- or multi-select combobox built on the headless {@link SelectEngine}.
 *
 * The trigger style is chosen with `@variant` (default `typeahead`):
 * - `typeahead`: single-select renders the trigger as a `role="combobox"` input; multi-select
 *   renders chips alongside that input. On mobile the input moves into the modal.
 * - `button`: a button trigger with the filter input inside the panel.
 * - `static`: a short, unsearchable list driven from the trigger (the native-`<select>`
 *   replacement).
 */
export default class DSelect extends Component<DSelectSignature> {
  /** The service that speaks announcements. */
  @service declare a11y: A11y;

  /** The device capabilities service. */
  @service declare capabilities: CapabilitiesService;

  /** The menu service, which opens the list in a menu or a modal. */
  @service declare menu: Menu;

  /** Opens and closes the list, and owns where focus goes. */
  interaction: DSelectInteraction;

  /**
   * What `DSelect` and `DSelectList` share: the engine, the announcer, the loading feedback and the
   * listbox.
   */
  host = new SelectHost({
    getA11y: () => this.a11y,
    args: this.args,
    getPresenter: () => this.presenter,
    canReport: () => this.interaction.canReport(),
    getMultiple: () => this.args.multiple,
    isLive: () =>
      !this.isDestroying &&
      this.interaction.isExpanded &&
      !this.interaction.isClosing,
    // A modal hides the trigger, so focus stays inside the panel.
    focusControl: () =>
      this.presenter.overlayIsModal
        ? this.focusInPanel()
        : this.interaction.focusControl(),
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
    getListboxId: () => this.listboxId,
    isStaticModal: () =>
      this.presenter.isStatic && this.presenter.overlayIsModal,
    shouldSuppressEntryCount: () => this.presenter.entryFocus !== "none",
  });

  /** The select's engine. */
  engine = this.host.engine;

  /** Decides when loading feedback shows. */
  feedback = this.host.feedback;

  /** Feeds the windowed listbox. */
  listbox = this.host.listbox;

  /** The select's variant and its ARIA. */
  presenter: DSelectPresenter = new DSelectPresenter({
    getArgs: () => this.args,
    engine: this.engine,
    shouldRenderInModal: (modalForMobile) =>
      this.menu.shouldRenderInModal(modalForMobile),
    isExpanded: () => this.interaction.isExpanded,
    activeListboxId: () => this.activeListboxId,
    usesDirectFocus: () => this.interaction.usesDirectFocus,
  });

  /** Sizes the popup to its widest option. */
  popupWidth = new PopupWidth({
    isModal: () => this.presenter.overlayIsModal,
  });

  /** Records eligibility after render; the session latch survives later presentation changes. */
  watchSelectionStrip = helperFn((_named, on) => {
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
    on.cleanup(() => cancel(check));
  });

  #listboxId = `d-select-listbox-${guidFor(this)}`;

  /**
   * @param owner - The owner.
   * @param args - The select's arguments.
   */
  constructor(owner: Owner, args: DSelectSignature["Args"]) {
    super(owner, args);
    this.interaction = new DSelectInteraction({
      engine: this.engine,
      presenter: this.presenter,
      announcer: this.host.announcer,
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
    return (
      [
        this.presenter.describeHeldLabels && this.engine.hasValue
          ? this.heldLabelsId
          : undefined,
        this.args.describedBy,
      ]
        .filter(Boolean)
        .join(" ") || undefined
    );
  }

  /** Stable association for the complete list of held labels. */
  get heldLabelsId(): string {
    return `${this.#listboxId}-held-labels`;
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

  /** The id of the panel's search input. */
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
  get selectionId(): string {
    return `${this.#listboxId}-selection`;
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
   * Asserts on a bare `disabled` attribute. The trigger root is a `div`, so the attribute does
   * nothing and the control stays interactive.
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
   * Returns focus inside the open panel: to the connected query, or the static modal's options,
   * or, with no option to take it, the focusable container around the panel.
   */
  @action
  focusInPanel(): void {
    if (this.interaction.filterInput?.isConnected) {
      this.interaction.focusInput();
      return;
    }
    const panel = document.querySelector(
      `.d-select__panel[data-select-id="${this.listboxId}"]`
    );
    if (!this.listbox.focusFirstOption()) {
      panel?.parentElement?.closest<HTMLElement>("[tabindex]")?.focus();
      // With `@hideSelected`, a removed item is listed again only once the change renders.
      schedule("afterRender", () => this.listbox.focusFirstOption());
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
      aria-required={{unless
        this.presenter.isDesktopTypeahead
        (if this.engine.ariaRequired "true")
      }}
      class="d-select"
      data-select-id={{this.listboxId}}
      data-selection-removal={{this.presenter.selectionRemovalSurface}}
      data-unresolved={{if this.engine.hasUnresolvedSelection "true"}}
      {{! Desktop typeahead owns the field id on its input; every other surface needs it on
        the root because no trigger input renders there. }}
      id={{unless this.presenter.isDesktopTypeahead @id}}
      role={{this.presenter.triggerRootRole}}
      tabindex={{this.presenter.triggerRootTabIndex}}
      ...attributes
      @ariaLabel={{this.presenter.ariaLabelText}}
      @ariaLabelledBy={{this.presenter.ariaLabelledBy}}
      {{! Where no side has room for the panel, it shrinks to the room on its side, and only
        its list scrolls, rather than being pushed back over the trigger. }}
      @constrainHeightToViewport={{true}}
      @contentClass={{this.contentClass}}
      @contentRole={{this.presenter.panelContentRole}}
      @crossAxisShift={{false}}
      {{! DMenu only vetoes its own trigger open; keyboard opens and edits check isLocked
        themselves. }}
      @disabled={{this.presenter.isLocked}}
      @fallbackPlacements={{this.fallbackPlacements}}
      @focusTarget={{this.interaction.focusTarget}}
      @groupIdentifier={{@menuGroupIdentifier}}
      @identifier={{@identifier}}
      {{! The panel is portaled, so Tab would follow the portal's place in the page. This keeps
        Tab moving between the trigger and the panel's controls. A panel with nothing focusable
        is unaffected. On mobile the modal owns focus. }}
      @inlineTabOrder={{true}}
      {{! The trigger's width is the popup's floor; the popup grows to its options from there,
        up to a ceiling the stylesheet sets. }}
      @matchTriggerMinWidth={{true}}
      @maxWidth="var(--d-select-content-max-width)"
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
      @triggerComponent={{dElement "div"}}
      {{! Typeahead: keep DMenu's default click-to-open (the whole trigger root opens the
        overlay) but disable close-on-click so clicking the already-open trigger/input does
        not toggle it shut, and focus the input on open. Only the caret closes it. }}
      @untriggers={{if
        this.presenter.isTypeahead
        this.interaction.emptyTriggers
      }}
      {{this.host.dataAttributes}}
      {{on "keydown" this.interaction.handleControllerKeydown capture=true}}
      {{on "keydown" this.interaction.handleTriggerRootKeydown}}
      {{on "focusout" this.interaction.handleTriggerRootFocusOut}}
      {{! eslint-disable-next-line ember/template-no-pointer-down-event-binding }}
      {{on "mousedown" this.interaction.preventTriggerBlur}}
      {{! Captured, so the caret's close runs before DMenu's own click opens the list again. }}
      {{on "click" this.interaction.closeFromCaret capture=true}}
      {{didInsert this.interaction.registerStaticController}}
      {{didUpdate
        this.interaction.registerStaticController
        this.presenter.overlayIsModal
      }}
      {{didInsert this.assertDisabledIsAnArg}}
      {{didInsert this.interaction.openOnInsert @openOn}}
    >
      <:trigger as |menuArgs|>
        <TriggerFrame
          @caption={{this.presenter.caption}}
          @captionId={{this.presenter.captionId}}
          @captionIsName={{this.presenter.captionIsName}}
          @caret={{this.presenter.caretIcon}}
          @caretTurn={{this.presenter.caretTurn}}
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
              @describedBy={{this.triggerDescribedBy}}
              @editing={{this.interaction.queryActive}}
              @engine={{this.engine}}
              @expanded={{menuArgs.expanded}}
              @fieldRendersInput={{this.presenter.isDesktopTypeahead}}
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
              @selection={{this.host.heldSelection}}
              @shouldCorrectKeyboardOcclusion={{this.interaction.shouldCorrectKeyboardOcclusion}}
              @shouldSelectOnFocus={{this.interaction.shouldSelectOnFocus}}
              @showMenu={{menuArgs.show}}
              @summarizeWhileExpanded={{and
                (not this.presenter.isTypeahead)
                this.presenter.panelListsSelection
              }}
              @triggerChipsInteractive={{this.presenter.triggerChipsInteractive}}
              {{! The raw @value keeps a stable identity, so resolving it doesn't churn each
                render the way engine.value would. }}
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
              @pending={{this.engine.pending}}
              @placeholder={{this.presenter.triggerPlaceholder}}
              @presenter={{this.presenter}}
              @registerInput={{this.interaction.registerTriggerInput}}
              @resolveSelection={{this.engine.resolveHeldRecord}}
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
        {{this.watchSelectionStrip}}
        {{this.host.watchLoadContext}}
        {{! A press on the panel's text keeps focus in the select; see preventPanelBlur. }}
        {{! eslint-disable-next-line ember/template-no-invalid-interactive }}
        <div
          class="d-select__panel"
          data-select-id={{this.listboxId}}
          {{easePanelHeight}}
          {{on "focusout" this.interaction.handlePanelFocusOut}}
          {{! eslint-disable-next-line ember/template-no-pointer-down-event-binding }}
          {{on "mousedown" this.interaction.preventPanelBlur}}
          {{this.popupWidth.registerPanel}}
          {{didInsert
            this.feedback.trackLoadFeedback
            this.engine.serverPending
            this.engine.serverRevealPending
          }}
          {{didUpdate
            this.feedback.trackLoadFeedback
            this.engine.serverPending
            this.engine.serverRevealPending
          }}
          {{willDestroy this.feedback.releaseLoadFeedback}}
        >
          <SelectPanel
            @blocks={{hash
              option=(has-block "option")
              selection=(has-block "selection")
              unresolved=(has-block "unresolved")
              groupHeader=(has-block "groupHeader")
              groupFooter=(has-block "groupFooter")
              skeleton=(has-block "skeleton")
              empty=(has-block "empty")
              error=(has-block "error")
              listHeader=(has-block "listHeader")
              footer=(and (has-block "footer") (not @suppressFooter))
            }}
            @filterInput={{this.interaction.filterInput}}
            @holdsLoading={{true}}
            @host={{this.host}}
            @label={{this.presenter.ariaLabelText}}
            @labelledBy={{this.presenter.ariaLabelledBy}}
            @limitId={{this.limitId}}
            @limitMessage={{unless
              this.engine.belowMinChars
              this.presenter.limitMessage
            }}
            @listboxId={{this.listboxId}}
            @locked={{this.presenter.isLocked}}
            @multiple={{@multiple}}
            @observeRow={{this.popupWidth.observeRow}}
            @onOptionMousedown={{this.interaction.preventPointerBlur}}
            @onRegisterListbox={{this.interaction.registerListbox}}
            @presenter={{this.presenter}}
            @resolveSelection={{this.engine.resolveHeldRows}}
            @returnToInput={{if
              this.presenter.isDesktopTypeahead
              this.interaction.focusInput
            }}
            @state={{hash
              filter=this.engine.filter
              appliedFilter=this.host.appliedFilter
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
            @strip={{hash
              show=this.interaction.showSelectionStrip
              focusFallback=this.focusInPanel
              focusStrip=this.interaction.focusStrip
              onRegisterRoving=this.interaction.registerStripRoving
              onResize=this.listbox.remeasureListbox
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
                    @searchField={{true}}
                    @searchIcon={{this.engine.config.searchIcon}}
                    @selection={{this.host.heldSelection}}
                    @shouldCorrectKeyboardOcclusion={{this.interaction.shouldCorrectKeyboardOcclusion}}
                    @showMenu={{menuArgs.show}}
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
                      @registerInput={{this.interaction.captureFilter}}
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
              {{~yield state config to="listHeader"~}}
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
        <DAsyncContent @asyncData={{this.host.heldSelection}}>
          <:loading></:loading>
          <:error></:error>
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
