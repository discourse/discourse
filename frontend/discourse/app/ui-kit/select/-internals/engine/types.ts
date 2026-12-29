import type { SelectResolvedOption } from "./resolved-option.ts";
import type { SelectOption, SelectOptionLike } from "./select-option.ts";
import type {
  SelectKindTexts,
  SelectTexts,
  SelectTextWrapper,
} from "./select-texts.ts";
import type { SelectionOrigin } from "./selection-updates.ts";

/** Core presentation values that extensions may override. */
export interface SelectPresentationConfig {
  /** The caret glyph, optionally chosen separately for each menu state. */
  caretIcon?:
    | string
    | Readonly<{
        /** The glyph while the menu is open. */
        open?: string;
        /** The glyph while the menu is closed. */
        closed?: string;
      }>;
  /** Suppresses trigger text when `texts.ariaLabel` supplies its accessible name. */
  iconOnly?: boolean;
  /**
   * Every text the select draws or speaks, merged per entry over the layers below.
   *
   * @see SelectText
   */
  texts?: SelectTexts;
  /** A decorative trailing icon in a search field that is not the trigger. */
  searchIcon?: string;
  /** Shows a status line, with a spinner, above the loading skeleton; off by default. */
  loadingStatus?: boolean;
  /** A decorative leading trigger icon. */
  icon?: string;
  /** Whether the trigger shows its caret. */
  showCaret?: boolean;
  /**
   * How the value can be emptied. `"keyboard"` (the default) lets Backspace and Delete empty it;
   * `"button"` also shows a clear control; `"never"` keeps a single value, which then can't take
   * a none option. A multi-select removes chips in every mode.
   */
  clearMode?: SelectClearMode;
  /** Adds a single-select "none" row that clears the value; off by default. */
  noneOption?: boolean;
  /** Says the field is required. It only announces: nothing stops the value being emptied. */
  ariaRequired?: boolean;
  /** An additive lock: a later extension cannot remove it. */
  disabled?: boolean;
  /**
   * The marker of the held options: an icon shown on held options, or a pair that shows
   * `selected` on held options and `unselected` on the others. Without one, a single select draws
   * a check, and `false` leaves it without a marker. A multi-select draws checkboxes without one,
   * and asserts on `false`.
   */
  markerIcon?: SelectMarkerIcon | false | null;
}

/** An icon for held options, or a pair of icons for held and other options. */
export type SelectMarkerIcon =
  | string
  | Readonly<{
      /** The icon on held options. */
      selected: string;
      /** The icon on the other options. */
      unselected: string;
    }>;

/** How a select's value can be emptied; see {@link SelectPresentationConfig.clearMode}. */
export type SelectClearMode = "never" | "keyboard" | "button";

/** The call site's presentation arguments, read before extensions. */
export interface SelectPresentationArgs extends SelectPresentationConfig {
  /** Id of the caller's visible caption, which names the control instead of `texts.ariaLabel`. */
  ariaLabelledBy?: string;
}

/** Core and declared recipe values, resolved together into an immutable snapshot. */
export type SelectConfig = Readonly<
  SelectPresentationConfig & Record<string, unknown>
>;

/** The attributes an attributes step adds to an option's element; fresh for every evaluation. */
export interface SelectOptionAttributes {
  /** Classes appended to the core classes; falsy entries are ignored. */
  classes: (string | false | null | undefined | 0)[];
  /** An explicit tooltip; a record's own title is never used implicitly. */
  title: string | undefined;
}

/**
 * A single record's value id. Records carry arbitrary, dynamically-keyed fields, so the
 * value read out of a record is `unknown` rather than a fixed scalar type.
 */
export type SelectId = unknown;

/**
 * The controlled value: a single id (or `null`) for single-select, or a (frozen) id
 * array for multi-select. `SelectId` is `unknown`, so the type doesn't check the array shape.
 */
export type SelectValue = SelectId | readonly SelectId[] | null;

/**
 * The data an option stands for: what the caller passed, as it is. Its fields are addressed
 * through `valueField` and `labelField`; none of them changes how the option behaves, which only
 * its settings do (see {@link selectOption}).
 */
export interface SelectRecord {
  [key: string]: unknown;
}

/** What a group's boundary rows know about the group they belong to. */
export interface SelectGroupInfo {
  /** The group's key, as `groupBy` returned it. */
  readonly key: SelectId;
}

/**
 * One held value, as the trigger, chips and strip list it: its stable `key`, its `value` and the
 * record it stands for. Its presentation is read from {@link SelectEngine#heldOption}.
 */
export interface SelectHeldRow {
  /** The row's key, built from the value's normalized key, so it stays the same across renders. */
  readonly key: string;
  /** The value, read from the record through `valueField`. */
  readonly value: SelectId;
  /**
   * The record shown for the value. It is the fallback record when the value couldn't be resolved.
   */
  readonly record: SelectRecord;
}

/**
 * One rendered line, computed as the final step before render (see
 * {@link SelectEngine#buildRows}): an option, or a line the engine draws between options. It
 * carries a stable `key` (never an index; models need no `id`), the `value` for selection, the
 * option and its record, and the row `flags` so components read state from one place.
 */
export interface SelectRow {
  /**
   * Stable `{{#each}}` key: the normalized value for a record, or an engine key (prefixed
   * `__ds:`) for a row the engine builds, such as a group row, which follows its group rather
   * than its position. A record key that already starts with the prefix is escaped.
   */
  key: string;
  /** The row's id (raw, from `valueField`). */
  value: SelectId;
  /** The record the row stands for, passed untouched to consumer blocks. */
  record: SelectRecord;
  /** The option behind the row, with its settings. */
  option: SelectOption;
  /**
   * What the row shows: its key's resolved option, or for a row that stands for no value key, a
   * resolved option of its own option.
   */
  resolved: SelectResolvedOption;
  /** The group a boundary row belongs to; absent on every other row. */
  group?: SelectGroupInfo;
  /** Row state, centralized so the template and option component don't re-derive it. */
  flags: {
    /** Whether this row's value is part of the current selection. */
    selected: boolean;
    /** Whether this option stays at the top while the list scrolls. */
    sticky: boolean;
    /** Whether the row cannot be activated (guards both pointer and keyboard). */
    disabled: boolean;
    /** Whether the consumer marked the record disabled. */
    reasonDisabled: boolean;
    /** Whether the selection cap prevents adding this option. */
    capDisabled: boolean;
    /** Whether this held row is locked, so it can't be deselected. */
    locked: boolean;
    /** A group header, text or action. */
    groupHeader: boolean;
    /** A group footer, text or action. */
    groupFooter: boolean;
    /**
     * A text header or text footer: structural, so it is skipped by selection, navigation, and
     * the option-position math (no `posInSet`/`setSize`). Rendered outside the option set. An
     * action header or footer is an option instead.
     */
    textBoundary: boolean;
    /** A divider row: structural like a header, but presentational and label-less. */
    divider: boolean;
    /** An action option: it runs its `onSelect` and never becomes a value. */
    action: boolean;
    /** The option that creates a value from the query. */
    create: boolean;
    /** The single-select option that clears the value. */
    none: boolean;
  };
  /**
   * Zero-based position among all list options, including disabled rows. Structural rows and
   * trigger/chip descriptors leave it undefined.
   */
  logicalIndex?: number;
  /**
   * Zero-based ordinal of the row's group, dense over every group shown, headed or not. Every
   * row the grouping emits carries it except splitters; ungrouped rows leave it undefined.
   */
  groupOrdinal?: number;
  /** Which text boundaries the row's group has, so its rows can be described by them. */
  groupText?: {
    /** Whether the group has a header text. */
    header: boolean;
    /** Whether the group has a footer text. */
    footer: boolean;
  };
  /**
   * 1-based position in the whole result set, independent of how many rows are mounted.
   * Stamped by {@link SelectEngine#buildRows} only; the trigger/chip path leaves it
   * undefined.
   */
  posInSet?: number;
  /**
   * Size of the whole result set when a source reports or derives one, and otherwise the count
   * of rows loaded so far — a source mid-paging under `hasMore: true` with no `total`, or one
   * stopped by the barren-page brake. Never `-1`: the ARIA sentinel for an unknown size has no
   * consistent implementation, so an honest count of the reachable rows is preferred and the
   * "more exists" half is announced instead.
   */
  setSize?: number;
}

/** What a source (`load` / `resolveValue`) call is asked for. */
export interface SelectLoadRequest {
  /** Resolved core and recipe values, supplied by the select engine. */
  config?: SelectConfig;
  /** Shallow snapshot of `@loadContext`, shared by every page of this query. */
  context?: Readonly<Record<string, unknown>>;
  /** Maximum page length requested from a paginated source. */
  limit?: number;
  /** Raw source offset for a paginated request. */
  offset?: number;
  /** Opaque cursor returned by the previous successful page; cleared for a new query. */
  cursor?: unknown;
  /**
   * The 1-based page number for a source that pages by number: 1 on a query's first request,
   * then one more after each settled page, barren pages included. A failed or abandoned
   * request is asked again under the same number. Set for `load` only.
   */
  page?: number;
  /** Cancels a superseded request. */
  signal?: AbortSignal;
}

/** A page from a server-backed source, with optional pagination metadata. */
export interface SelectLoadResponse {
  /** The page returned for the requested offset: records, or records wrapped with settings. */
  options: SelectOptionLike[];
  /** Opaque continuation value passed unchanged to the next request as `opts.cursor`. */
  cursor?: unknown;
  /**
   * The source's true result count when available. This is a fact about the whole set and
   * is carried forward across responses for the current query. It also licenses another
   * fetch on its own: a total above the rows returned so far means more remain.
   */
  total?: number;
  /**
   * Whether another page exists. This applies only to this response and is not carried
   * forward. `true` promises the next requested offset will yield rows not already returned.
   *
   * `false` always ends paging. `true` asks for another page until the loaded options reach a
   * declared `total`. Omitted, a `total` above the loaded count asks for another page, and
   * otherwise the rows returned are taken as the whole set.
   */
  hasMore?: boolean;
}

/** Shapes accepted from a select source. */
export type SelectLoadResult = SelectOptionLike[] | SelectLoadResponse;

/** A frozen read-only view of the engine state passed to an `extraOptions` builder. */
export interface SelectSnapshot {
  /** The current filter text. */
  filter: string;
  /**
   * The search the listed options answer. While a new search loads, the previous options stay
   * listed and this still names their search. Options that belong with those rows, such as a
   * shortcut shown only for an empty search, should follow it rather than `filter`.
   */
  appliedFilter: string;
  /** The held value. */
  value: SelectValue;
  /** Whether anything is held. */
  hasValue: boolean;
}

/** Options for {@link SelectControl#reload}. */
export interface SelectReloadRequest {
  /**
   * Shows the loading state at once instead of after the usual delay, for a reload that changes
   * what the list shows (a different source), where the current rows are already wrong.
   */
  immediate?: boolean;
}

/**
 * The live handle for action rows and content, config, load, and change extensions.
 * The object stays frozen for the select's life. Its methods are for event time,
 * never for render-time callbacks, and do nothing once the select is destroyed.
 */
export interface SelectControl {
  /** The held value. */
  readonly value: SelectValue;
  /** The current filter text. */
  readonly filter: string;
  /** Whether asynchronous update work is in flight. */
  readonly pending: boolean;
  /** Closes the overlay. */
  close(): void;
  /** Selects a record, honouring the settings of an option passed instead. */
  select(entry: SelectOptionLike): void;
  /**
   * Adds eligible entries in one change, skipping disabled and action options; single-select
   * chooses the first new one.
   */
  selectMany(entries: readonly SelectOptionLike[]): void;
  /** Removes a record if held; single-select clears its held record. */
  deselect(entry: SelectOptionLike): void;
  /** Clears a nonempty selection. */
  clear(): void;
  /** Starts a new query without superseding a pending update. */
  reload(request?: SelectReloadRequest): void;
  /** Runs event-time work with write authority until it ends or is superseded. */
  update(
    work: (scope: SelectUpdateScope) => void | Promise<void>
  ): Promise<void>;
}

/**
 * The write authority and cancellation signal of one update, without overlay or update
 * controls.
 */
export interface SelectUpdateScope {
  /**
   * Cancels work with an `AbortError` when superseded or destroyed.
   * Own writes, reloads, and a pure `current` read do not abort it.
   */
  readonly signal: AbortSignal;
  /** Whether this update still owns the live value. A pure read. */
  readonly current: boolean;
  /** Selects a record while current and unlocked. */
  select(entry: SelectOptionLike): void;
  /** Adds eligible entries in one change; single-select chooses the first new one. */
  selectMany(entries: readonly SelectOptionLike[]): void;
  /** Removes a held record while current and unlocked. */
  deselect(entry: SelectOptionLike): void;
  /** Clears a nonempty selection while current and unlocked. */
  clear(): void;
}

/**
 * Builds a group's header or footer from its key and surviving options: text, an action option,
 * or nullish for none.
 */
export type SelectGroupBoundaryBuilder = (
  key: SelectId,
  options: readonly SelectOption[],
  config: SelectConfig
) => string | SelectOption | null | undefined;

/** Builds the held records from the resolved config. */
export type SelectValueRecordsBuilder = (
  config: SelectConfig
) => SelectOptionLike | SelectOptionLike[];

/** What `onChange`, `onSelect` and `onDeselect` receive besides the values and records. */
export interface SelectChange {
  /**
   * `"clear"` when the selection was cleared (locked values stay); absent when records were removed
   * one by one.
   */
  reason?: "clear";
  /** The config snapshot shared with the change middleware. */
  config: SelectConfig;
}

/**
 * A selection callback. The values are an id or `null` and its record for a single select, and
 * arrays for a multi-select.
 */
export type SelectChangeHandler = (
  value: SelectValue,
  records: SelectRecord | SelectRecord[] | null,
  change: SelectChange
) => void;

/**
 * The call site's arguments, as a select passes them to its engine: the component's own
 * argument object, read on every access, so a changed `@arg` reaches every reader. The few the
 * engine is built around can't change (`builtAround` in select-args.ts). Function arguments are
 * called with no receiver.
 */
export interface SelectEngineInit extends SelectPresentationArgs {
  /** Multi-select when true (drives value shape, chips, and close-on-select). */
  multiple?: boolean;

  /**
   * The controlled value: a single select's id or `null`, a multi-select's id array. Read on
   * every access; an array edited in place must be a tracked collection.
   */
  value?: SelectValue;

  /** The recipe's data, passed to extensions as `context.kindContext`, such as its scope. */
  kindContext?: object;

  /**
   * The call site's data, passed to extensions as `context.instanceContext`, such as the
   * topic being edited.
   */
  instanceContext?: object;

  /** Omits held options when composing the list. Defaults to false. */
  hideSelected?: boolean;

  /** Recipe config keys and base values; keys are fixed at construction. Requires `kind`. */
  kindConfig?: Record<string, unknown>;

  /**
   * The recipe's texts: defaults for engine texts and the texts it declares. A recipe built on
   * another may pass a list, lowest first, so its functions can read or defer to the inner
   * recipe's entries (see {@link SelectKindTexts}). Its non-engine keys are fixed at
   * construction. Requires `kind`.
   */
  kindTexts?: SelectKindTexts;

  /**
   * The recipe's final say over a text, applied once to the result of every layer. Keys are fixed
   * at construction; required texts can't be wrapped. Requires `kind`.
   */
  kindTextWrappers?: Readonly<Record<string, SelectTextWrapper | undefined>>;

  /** The recipe or family name, fixed at construction. */
  kind?: string;

  /** The call-site name, fixed at construction. */
  identifier?: string;

  /**
   * A static array (or `(config) => array`) of records and options — the client-only source.
   * Provide this or `load`, not both.
   */
  options?:
    | SelectOptionLike[]
    | ((config: SelectConfig) => SelectOptionLike[] | null | undefined);

  /**
   * `(filter, { signal, offset, limit, page, cursor, context, config }) => options | { options, total?, hasMore?, cursor? }`,
   * synchronously or as a promise. Pagination starts without a limit so the source defines
   * its page size.
   *
   * A response that declares neither `total` nor `hasMore` — including a bare array — is
   * taken as the complete set, so a paginating source **must** declare one of them or only
   * its first page is ever shown.
   *
   * Never called during a render, so it may write tracked state. State it reads is not
   * tracked: a change to it never re-asks the source. Supply `loadContext` for reactive inputs,
   * or call `reload()` explicitly.
   */
  load?: (
    filter: string,
    opts: SelectLoadRequest
  ) => SelectLoadResult | Promise<SelectLoadResult>;

  /**
   * The loader inputs whose own keys and values determine whether the list reloads. An array
   * entry compares by its elements, one level deep; every other entry compares by identity.
   */
  loadContext?: Readonly<Record<string, unknown>>;

  /**
   * Client-filter field name or `(record, term, config) => boolean`. Defaults to a substring
   * match on `labelField`. A function gets the query lowercased.
   */
  filterBy?:
    | string
    | ((record: SelectRecord, term: string, config: SelectConfig) => boolean);

  /**
   * Minimum filter length before the list searches, a whole number of 2 or more. Omitted, any input searches;
   * a minimum of 1 would be the same, so it asserts. A query shorter than this — including
   * the empty query — is "below threshold": the list issues no source call and the component
   * shows a keep-typing hint. See {@link SelectEngine#belowMinChars}.
   */
  minChars?: number;

  /**
   * How long a filter change waits before asking a server source: `true` uses the shared input
   * delay, a number sets the milliseconds, `false` asks at once. Omitted, it waits only when the
   * loader last answered with a promise. A client source filters at once, so it asserts there. See {@link SelectEngine#filterDebounceDelay}.
   */
  debounce?: boolean | number;

  /**
   * Caps the server options the list shows, with a hint to narrow the search. The loader is not
   * told it, so a page can bring more rows than are shown; the extra rows are kept, and
   * changing the cap needs no request. A whole number of 1 or more; uncapped by default.
   */
  maxLoaded?: number;

  /**
   * Hard cap on a multi-select's selection count. Ignored when not `multiple`; `false` means
   * no cap. Numbers below `1` and NaN also mean no cap but warn once per engine in development.
   * At the cap every unselected ordinary option reports itself disabled, and no create row is
   * offered. See {@link SelectEngine#atMaximum}.
   *
   * The cap is checked against the value at activation, so a parent that applies changes late
   * can exceed it. It never trims a value that arrives over the cap.
   */
  maximum?: number | false;

  /**
   * Advisory minimum for a multi-select: it drives {@link SelectEngine#belowMinimum} and the
   * limit messaging only. It never blocks removal (only {@link lockedValues} does). The select
   * doesn't enforce it, so the code that uses the value must check it.
   */
  minimum?: number;

  /**
   * Held ids of a multi-select that no change may drop, matched by key (see
   * {@link normalizeKey}). Removing one, clearing, and any change that would leave one out are
   * refused; clearing keeps them. They must be a subset of the held value, and the engine never
   * adds them: the caller keeps them in its value. They count toward {@link maximum}.
   * Development builds assert when the list isn't an array, isn't held, or is given to a
   * single select.
   */
  lockedValues?: readonly SelectId[];

  /** Field holding a record's value. Defaults to `"id"`. */
  valueField?: string;

  /**
   * Maps an id's string form to the key that decides whether two ids are the same option.
   * Without it, ids are the same only when their string forms match exactly, so `"sam"` and
   * `"Sam"` are two options. Pass one when the domain matches ids loosely, for example a
   * lowercasing one for usernames. Matching, de-duplication and held-value resolution use the
   * key; emitted values keep the spelling they arrived with. It can't change after construction.
   */
  normalizeKey?: (key: string) => string;

  /** Field holding a record's label. Defaults to `"name"`. */
  labelField?: string;

  /**
   * Field holding a record's icon name. Without it, an option shows an icon only when given one.
   */
  iconField?: string;

  /**
   * Field holding a record's description. Without it, an option shows a description only when
   * given one.
   */
  descriptionField?: string;

  /**
   * Already-resolved record(s) for the ids in `value`, so the trigger displays them without a
   * fetch. It selects nothing on its own: every entry is looked up BY `value`, so supplying
   * this without a matching `value` shows the placeholder.
   *
   * Unlike a resolver, it is read reactively, so records may arrive after mount — a consumer
   * loading them itself can hand them over when they land and every selection surface
   * refreshes. Pass a new list or record rather than changing one in place, unless it is
   * tracked; a record's id must never change in place. A resolver cannot do that: its outcome
   * is cached, including the failure, and only `reload()` retries it.
   *
   * A function receives the resolved config and returns the records, so a held record's name can
   * come from a text (`renderSelectText(config, key)`). It is rebuilt when the config or what it
   * reads changes.
   */
  valueRecords?:
    | SelectOptionLike
    | SelectOptionLike[]
    | SelectValueRecordsBuilder;

  /**
   * `(value, { signal, config }) => record | Promise<record>`, used to resolve a value id to its
   * display record when it isn't already known.
   */
  resolveValue?: (
    value: SelectId,
    opts: SelectLoadRequest
  ) => SelectRecord | Promise<SelectRecord | undefined> | undefined;

  /**
   * Batch counterpart to `resolveValue` for multi-select:
   * `(values, { signal, config }) => records | Promise<records>`. The engine calls it once for
   * the uncached ids (cached / seeded ids are skipped) so N chips never mean N requests. Omitted or errored
   * ids become fallbacks.
   */
  resolveValues?: (
    values: SelectId[],
    opts: SelectLoadRequest
  ) => SelectRecord[] | Promise<SelectRecord[]>;

  /**
   * Enables the create-on-the-fly option; a function `(filter, records, config) => boolean`
   * gates it dynamically against the displayed query and its loaded records.
   */
  allowCreate?:
    | boolean
    | ((
        filter: string,
        records: SelectRecord[],
        config: SelectConfig
      ) => boolean);

  /**
   * `(filter, config) => record` producing the record the create option stands for. Name it by
   * its value text; the engine makes it the create option and supplies the "Add" wording.
   */
  createOption?: (filter: string, config: SelectConfig) => SelectOptionLike;

  /**
   * `(value, config) => record` producing the fallback for a held id that could not be resolved,
   * so a recipe can name it (e.g. `Topic #123`) instead of showing the bare id. The record must
   * carry that id on `valueField`; one for another id gives way to the default, with a
   * development warning. The engine keeps the record as returned and knows it as unresolved
   * until a real answer returns it (see {@link SelectEngine#isUnresolvedRecord}). Defaults to
   * the id itself on `labelField`.
   */
  createUnresolvedRecord?: (
    value: SelectId,
    config: SelectConfig
  ) => SelectRecord;

  /**
   * `(snapshot, config) => options` the select adds beside its source (e.g. an "uncategorized"
   * option or an action). They lead the list, or end it with `position: "end"`, and no query
   * filters them.
   */
  extraOptions?: (
    snapshot: SelectSnapshot,
    config: SelectConfig
  ) => SelectOptionLike[];

  /**
   * Groups the filtered options by a record field name or `(record, config) => key`. A group
   * without a header gets a line above it, except at the head of the list or when
   * `groupDividers` is false. A client source merges every row of a key into one group. A source
   * that pages groups consecutive rows, so a later page only extends the last group or adds new
   * ones, and a key that comes back starts another group.
   */
  groupBy?: string | ((record: SelectRecord, config: SelectConfig) => SelectId);

  /**
   * Whether a group without a header gets a line above it, separating it from the group before.
   * Defaults to true. Pass false when groups only place footers and the list should read as one
   * continuous list.
   */
  groupDividers?: boolean;

  /**
   * `(key, options, config) => text | actionOption | null` builds a group's header. Text renders
   * a presentational header; an action option renders a navigable action row. A group with no
   * header of either kind gets an unlabeled divider instead (see `groupDividers`). `options` are
   * the group's surviving options, frozen; for the last group of a source that pages, the
   * options loaded so far. Runs during render, so it must be pure, and it must return nullish
   * for an `undefined` key.
   */
  groupHeader?: SelectGroupBoundaryBuilder;

  /**
   * Builds a group's footer, with the same signature and results as `groupHeader`. For a
   * source that pages, the last group's footer waits until the source can no longer grow, so
   * rows already shown never move.
   */
  groupFooter?: SelectGroupBoundaryBuilder;

  /**
   * Called for the values picked, including a held value picked again, once the pick commits
   * and after `onChange`. A re-pick changes nothing, so it is reported at once.
   */
  onSelect?: SelectChangeHandler;

  /** Called for the values that left the selection, after `onChange` and before `onSelect`. */
  onDeselect?: SelectChangeHandler;
}

/** What the host gives its engine besides the call site's arguments. */
export interface SelectEngineHooks {
  /** Whether the select holds several values, when the host decides it. Defaults to `multiple`. */
  multiple?: () => boolean | undefined;

  /** Whether selection writes are locked. Defaults to false. */
  locked?: () => boolean;

  /**
   * Called when the value changes, with the whole next value. The parent applies `nextValue` to
   * `@value`. The engine also passes the change's `origin`, which the component keeps to itself.
   */
  onChange?: (
    nextValue: SelectValue,
    records: SelectRecord | SelectRecord[] | null,
    change: SelectChange & {
      /** The programmatic intent behind this change, absent for hand picks. */
      origin?: SelectionOrigin;
    }
  ) => void;

  /** Called when a list reload invalidates result announcements. */
  onReloadList?: () => void;

  /** Called when a programmatic pick confirms an already held record. */
  onReconfirm?: (record: SelectRecord, origin: SelectionOrigin) => void;

  /** Called when a batch adds nothing because every eligible record was held or over the limit. */
  onBulkUnchanged?: (skipped: { held: number; limit: number }) => void;

  /** Called when asynchronous work becomes pending; the reader checks its authority. */
  onUpdateStart?: (isCurrent: () => boolean) => void;

  /** Asks the overlay to close. */
  requestClose?: () => void;
}
