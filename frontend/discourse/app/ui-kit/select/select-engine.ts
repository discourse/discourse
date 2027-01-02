import { DEBUG } from "@glimmer/env";
import { cached } from "@glimmer/tracking";
import { createCache, getValue } from "@glimmer/tracking/primitives/cache";
import { untrack } from "@glimmer/validator";
import { assert, warn } from "@ember/debug";
import { isDestroying, registerDestructor } from "@ember/destroyable";
import { bind } from "discourse/lib/decorators";
import { INPUT_DELAY } from "discourse/lib/environment";
import { makeArray } from "discourse/lib/helpers";
import SelectExtensions, {
  SELECT_CLEAR_MODES,
  type SelectChangeContext,
  type SelectResolvedContext,
} from "discourse/ui-kit/select/-internals/engine/extensions";
import ListComposer from "discourse/ui-kit/select/-internals/engine/list-composer";
import SelectArgsView from "discourse/ui-kit/select/-internals/engine/select-args";
import {
  entryRecord,
  isSelectOption,
  optionKind,
  recordOf,
  type SelectOption,
  selectOption,
  type SelectOptionLike,
} from "discourse/ui-kit/select/-internals/engine/select-option";
import {
  filterLocal,
  localOptions,
  PagedSource,
  SelectState,
} from "discourse/ui-kit/select/-internals/engine/select-sources";
import { renderSelectText } from "discourse/ui-kit/select/-internals/engine/select-texts";
import ValueResolver, {
  type StagedPick,
} from "discourse/ui-kit/select/-internals/engine/value-resolver";
import EngineControl from "./-internals/engine/engine-control.ts";
import {
  mergeContributions,
  ResolvedOptions,
  type ResolvedOptionView,
  type SelectResolvedOption,
} from "./-internals/engine/resolved-option.ts";
import SelectionUpdates, {
  type SelectionOrigin,
} from "./-internals/engine/selection-updates.ts";
import type {
  SelectChange,
  SelectChangeHandler,
  SelectClearMode,
  SelectConfig,
  SelectControl,
  SelectEngineHooks,
  SelectEngineInit,
  SelectHeldRow,
  SelectId,
  SelectLoadRequest,
  SelectMarkerIcon,
  SelectOptionAttributes,
  SelectRecord,
  SelectReloadRequest,
  SelectRow,
  SelectUpdateScope,
  SelectValue,
} from "./-internals/engine/types.ts";

/** Every text DSelect draws or speaks, and how recipes render them from a resolved snapshot. */
export {
  DEFAULT_SELECT_TEXTS,
  renderSelectText,
  type SelectCoreTextKey,
  type SelectCoreTexts,
  type SelectKindTexts,
  type SelectText,
  type SelectTextContext,
  type SelectTexts,
  type SelectTextValues,
  type SelectTextWrapper,
} from "discourse/ui-kit/select/-internals/engine/select-texts";

/** The engine's public types: its inputs, rows, loads, control and changes. */
export type {
  SelectId,
  SelectValue,
  SelectRecord,
  SelectGroupInfo,
  SelectHeldRow,
  SelectRow,
  SelectLoadRequest,
  SelectLoadResponse,
  SelectLoadResult,
  SelectSnapshot,
  SelectReloadRequest,
  SelectControl,
  SelectUpdateScope,
  SelectGroupBoundaryBuilder,
  SelectValueRecordsBuilder,
  SelectChange,
  SelectChangeHandler,
  SelectEngineHooks,
  SelectEngineInit,
} from "./-internals/engine/types.ts";

/** The frozen config snapshot recipes receive in their callbacks and blocks. */
export type { SelectConfig };

/** How a select's value can be emptied, as `@clearMode` takes it. */
export type { SelectClearMode };

/** An icon for held options, or a pair of icons for held and other options, as `@markerIcon` takes it. */
export type { SelectMarkerIcon };

/** An option as the select resolved it from every source: what its blocks receive. */
export type { SelectResolvedOption };

/** What the select lists, and how a record is given settings. */
export {
  recordOf,
  selectOption,
  type SelectOption,
  type SelectOptionDivider,
  type SelectOptionLike,
  type SelectOptionPosition,
  type SelectOptionSettings,
} from "discourse/ui-kit/select/-internals/engine/select-option";

/** An option a paste can match, with the key and label it matches by. */
interface PasteCandidate {
  /** The option as the list shows it. */
  option: SelectOption;
  /** Its normalized value key, or `null` when it has none. */
  key: string | null;
  /** Its label as text. A pasted line can match it too. */
  label: string;
  /** The record it stands for. */
  record: SelectRecord;
}

/** A record's label field as a string, or `""` when it has none. */
function selectRecordLabel(
  record: SelectRecord | null | undefined,
  labelField = "name"
): string {
  return String(record?.[labelField] ?? "");
}

/** The option an entry was passed as, if it was one. A bare record has no settings. */
function optionOf(entry: SelectOptionLike): SelectOption | undefined {
  return isSelectOption(entry) ? (entry as SelectOption) : undefined;
}

/**
 * Whether an option is a kind that can become a value: not an action, not a drawn line. Whether
 * it is disabled is judged on the key's merged resolved option instead.
 */
function isPickable(option: SelectOption | undefined): boolean {
  if (!option) {
    return true;
  }
  const kind = optionKind(option);
  return (
    !option.action &&
    kind !== "text-header" &&
    kind !== "text-footer" &&
    kind !== "divider"
  );
}

/** The held locked keys, and why the input breaks the contract when it does. */
type LockedKeys = {
  /** The normalized keys of the held locked values. */
  keys: ReadonlySet<string | null>;
  /** Why `@lockedValues` breaks its contract, when it does. Development builds assert with it. */
  problem?: string;
};

const NO_LOCKED_KEYS: LockedKeys = Object.freeze({
  keys: Object.freeze(new Set<string | null>()),
});

/**
 * The multi-select's default markers: an empty box, and a checked box on held options. Both are
 * the hollow variants, because the solid checked box is not in the icon sprite.
 */
const CHECKBOX_MARKERS = Object.freeze({
  selected: "far-square-check",
  unselected: "far-square",
});

/**
 * Headless controller for the select family. The parent owns `@value`; the engine reads it live
 * and never stores it. It owns the filter, the reload nonce and the record ledger, builds the
 * rows, and reports each change through `onChange`, `onDeselect` and `onSelect`.
 */
export default class SelectEngine {
  #state = new SelectState();

  /** Whether the `@options` plus `@load` warning has fired; it fires once per engine. */
  #dualSourceWarned = false;

  #args: SelectArgsView;
  #valueResolver: ValueResolver;

  /** The resolved options every surface shows, one per value key, built over the record ledger. */
  #resolved: ResolvedOptions;

  /**
   * The client list, read once while what the builder reads through tracking is unchanged, so a
   * builder that allocates its records still gives each key one record.
   */
  #localInputs = createCache(() => localOptions(this.#args));

  /**
   * The held options at rest, by key, re-derived when the held records or anything native
   * content reads changes, and never by typing.
   */
  #heldView = createCache(() => this.#composeHeldView());

  /** The held keys the held options' memo was last pruned to. */
  #memoHeldKeys?: ReadonlySet<string | null>;

  /** The extras at rest, built for an empty query and rebuilt when what they read changes. */
  #extrasAtRest = createCache(() => this.#listComposer.extraOptionsAtRest());
  #selectionUpdates: SelectionUpdates;

  /** The held ids, deduped and frozen, read once per change of `@value`. */
  #valueArray = createCache(() =>
    Object.freeze(
      this.#args.dedupeValues(makeArray(this.#args.live.value) as SelectId[])
    )
  );

  /** A single select's held id, normalized once per change of `@value`. */
  #singleValue = createCache(() =>
    this.#args.singleValue(this.#args.live.value)
  );

  /** The keys of the held ids. */
  #selectedKeys = createCache(
    () =>
      new Set(
        this.#heldValues.map((value) => this.#args.valueKey(value))
      ) as ReadonlySet<string | null>
  );

  /**
   * The held ids no change may drop. Only held ids count, so a contract breach reported in
   * development behaves in production as if the unheld ids were never given.
   */
  #lockedKeyCheck = createCache(() => this.#checkLockedKeys());

  #listComposer: ListComposer;

  /** The server source, when the select has a loader; a client source needs none. */
  #paged?: PagedSource;
  #control: SelectControl;
  #atRestControl: SelectControl;
  #requestLoadContext?: Readonly<Record<string, unknown>>;

  /** The query an immediate reload started, compared with the live {@link queryKey}. */
  #immediateQueryKey: string | null = null;

  /** Sealed declarations collected once, before source validation. */
  #extensions: SelectExtensions;

  /**
   * @param args - The call site's arguments, read live; every key is documented on
   *   {@link SelectEngineInit}.
   * @param hooks - The host's callbacks, documented on {@link SelectEngineHooks}.
   */
  constructor(args?: SelectEngineInit, hooks?: SelectEngineHooks) {
    this.#args = new SelectArgsView(args, hooks);
    this.#control = new EngineControl(this);
    this.#atRestControl = new EngineControl(this, true);
    this.#valueResolver = new ValueResolver({
      args: this.#args,
      localRecord: (key) =>
        this.#args.fixed.isAsync
          ? undefined
          : this.#args.findOption(this.#localOptions(), key)?.record,
      extraRecord: (key) =>
        this.#args.findOption(getValue(this.#extrasAtRest) ?? [], key)?.record,
      heldKeys: () => this.#heldKeys,
    });
    this.#resolved = new ResolvedOptions({
      fields: () => ({
        labelField: this.#args.labelField,
        iconField: this.#args.live.iconField,
        descriptionField: this.#args.live.descriptionField,
      }),
      valueOf: (record) => this.#args.recordValue(record),
      recordFor: (key, view) => {
        const record = this.#valueResolver.recordForView(key, view.input)!;
        return { record, unresolved: this.isUnresolvedRecord(record) };
      },
      contributions: (key, view, record) => ({
        view: view.input,
        valueRecords: this.#args.valueRecordEntryFor(key),
        pick: this.#valueResolver.pickFor(key),
        answer: this.#valueResolver.answerFor(key, record),
      }),
      unresolvedLabel: (record) =>
        this.#isCustomUnresolvedRecord(record)
          ? undefined
          : this.text("unresolvedValue", {
              value: String(record[this.#args.fixed.valueField] ?? ""),
            }),
    });
    this.#selectionUpdates = new SelectionUpdates({
      engine: this,
      args: this.#args,
      state: this.#state,
    });
    registerDestructor(this, () => {
      this.#selectionUpdates.supersede();
      this.#valueResolver.abortPending();
    });
    this.#listComposer = new ListComposer({
      args: this.#args,
      applyContent: (options, context) =>
        this.#extensions.applyContent(options, context, (entry) =>
          this.#args.wrapEntry(entry)
        ),
      getFilter: () => this.#state.filter,
      getValue: () => this.value,
      getHasValue: () => this.hasValue,
      isSelected: (entry) => this.isSelected(entry),
      isLockedValue: (value) => this.isLockedValue(value),
      getAtMaximum: () => this.atMaximum,
      getTotal: () => this.total,
      viewRecord: (key, input) => this.#valueResolver.recordForView(key, input),
      knownRecord: (value) => {
        const record = this.#valueResolver.resolveOneSync(value);
        return record && !this.#valueResolver.isUnresolvedRecord(record)
          ? record
          : undefined;
      },
      resolvedOptionFor: (key, input) =>
        this.resolvedOptionFor(key, { kind: "list", input }),
      peekOption: (key, input) =>
        this.#resolved.peek(key, { kind: "list", input }),
      rowOption: (input) => this.#resolved.rowOption(input),
      keepOptions: (keys) => {
        const shown = new Set(keys);
        const kept = new Set(keys);
        for (const key of this.#heldKeys) {
          if (key != null) {
            kept.add(key);
          }
        }
        this.#resolved.pruneList(kept, shown);
      },
      noteVisible: (visible, input) => this.#paged?.noteVisible(visible, input),
      canGrow: () => this.#paged?.mayGrow() ?? false,
      getContentContext: () => ({
        ...this.#extensionContext(),
        control: this.#control,
      }),
    });
    if (this.#args.load) {
      this.#paged = new PagedSource({
        resolveLoad: (filter) => this.#resolveLoad(filter),
        state: this.#state,
        getMaxLoaded: () => this.#maxLoaded(),
        keyOf: (option) =>
          this.#args.valueKey(this.#args.recordValue(option.record)),
        wrap: (entries) => this.#args.wrapPage(entries),
        onAccept: (accepted) => this.#valueResolver.sightPage(accepted),
      });
    }
    this.#extensions = new SelectExtensions(
      {
        kind: this.kind,
        identifier: this.identifier,
      },
      this.#args.live.kindConfig,
      {
        kindTexts: this.#args.live.kindTexts,
        kindTextWrappers: this.#args.live.kindTextWrappers,
      }
    );
    this.#args.attachResolvedOptions(() => this.config);
    // Catch a both-sources misconfiguration up front (before any menu opens); the same
    // check also runs per load for a live `options` source that turns non-empty later.
    if (DEBUG) {
      this.#warnDualSource();
    }
    // Checked here, during render, because the resolver's own check runs inside an async
    // data source that turns a throw into a rejection instead of failing the render.
    if (DEBUG && this.hasValue) {
      this.#valueResolver.assertCanResolve(this.value);
    }
  }

  /** The current filter term. */
  get filter(): string {
    return this.#state.filter;
  }

  /** Identifies a query across its pages, including explicit reloads of the same filter. */
  get queryKey(): string {
    return JSON.stringify([this.#state.nonce, this.#state.filter]);
  }

  /**
   * Whether the current query came from `reload({ immediate: true })`, so its loading state
   * shows without the usual delay. Any later query, typed or reloaded, clears it.
   */
  get immediateLoadFeedback(): boolean {
    // The tracked key is read first, so every reader re-runs when a reload marks it.
    const key = this.queryKey;
    return this.#immediateQueryKey !== null && this.#immediateQueryKey === key;
  }

  /**
   * The controlled value, normalized and memoized from the consumer's tracked state.
   *
   * @returns A frozen id array (multiple) or a single id / `null`.
   */
  get value(): SelectValue {
    return this.#args.multiple ? this.#heldValues : getValue(this.#singleValue);
  }

  /** One reactive options pass shared by the engine, presenter, and every rendered row. */
  @cached
  get config(): SelectConfig {
    if (DEBUG) {
      this.#args.assertFixed();
    }
    const args = this.#args.live;
    const noneOption = args.noneOption;
    // Values are unique by contract (selection identity, row keys), so grouping by the value
    // field deterministically yields one group per row. This certain misuse fails loudly; a
    // function `groupBy` can express the same mapping, but its outcome has no static tell.
    assert(
      `DSelect: \`@groupBy\` ("${String(args.groupBy)}") is the value field, so every row ` +
        `would become its own group. Group by a coarser key.`,
      typeof args.groupBy !== "string" ||
        args.groupBy !== this.#args.fixed.valueField
    );
    assert(
      `DSelect: \`@clearMode\` must be ${SELECT_CLEAR_MODES.map(
        (mode) => `"${mode}"`
      ).join(", ")}, not ${String(args.clearMode)}.`,
      args.clearMode === undefined ||
        SELECT_CLEAR_MODES.includes(args.clearMode)
    );
    assert(
      'DSelect: `@clearMode="never"` keeps a value, so it can\'t also take `@noneOption`, ' +
        "which would empty it.",
      args.clearMode !== "never" || this.multiple || !noneOption
    );
    const readValue = () => this.value;
    return this.#extensions.resolveOptions(
      {
        caretIcon: args.caretIcon,
        iconOnly: args.iconOnly,
        searchIcon: args.searchIcon,
        icon: args.icon,
        showCaret: args.showCaret,
        clearMode: args.clearMode,
        noneOption,
        ariaRequired: args.ariaRequired,
        loadingStatus: args.loadingStatus,
        disabled: args.disabled,
        markerIcon: args.markerIcon,
      },
      this.#args.live.kindConfig,
      {
        kind: this.kind,
        identifier: this.identifier,
        kindContext: this.#args.kindContext,
        instanceContext: this.#args.instanceContext,
        multiple: this.multiple,
        // Read on demand, so a selection resolves the config again only when a step reads the
        // value. Otherwise everything that reads the config, such as the markers, renders again.
        get value() {
          return readValue();
        },
        control: this.#control,
      },
      {
        kindTexts: this.#args.live.kindTexts,
        texts: this.#args.live.texts,
        wrappers: this.#args.live.kindTextWrappers,
        multiple: this.multiple,
        labelledBy: !!args.ariaLabelledBy,
      }
    );
  }

  /** Whether anything is selected. */
  get hasValue(): boolean {
    return this.#args.multiple
      ? this.#heldValues.length > 0
      : this.value != null;
  }

  /**
   * The none option's label while it is what an empty single select holds, or `null`. Picking
   * none and choosing nothing are the same value, so the field shows none rather than a prompt.
   */
  get heldNoneLabel(): string | null {
    if (this.hasValue || this.pending) {
      return null;
    }
    return this.#args.noneLabel;
  }

  /**
   * Whether the options keep a column for the marker of the held ones. A multi-select always
   * does. A single select does only with a `markerIcon`, and only while it holds a value or
   * its none option, because an empty column would only indent the options.
   */
  get showsSelectionMarkers(): boolean {
    const icon = this.config.markerIcon;
    assert(
      "DSelect: `markerIcon: false` is for single selects. A multi-select needs its " +
        "markers to show which options are held.",
      icon !== false || !this.multiple
    );
    if (this.#args.hideSelected) {
      return false;
    }
    return (
      this.multiple ||
      (!!icon && (this.hasValue || this.heldNoneLabel !== null))
    );
  }

  /**
   * The icons marking options: `selected` on held ones, and `unselected`, when there is one, on
   * the others. A multi-select without a `markerIcon` draws a checkbox.
   */
  get markerIcons(): Readonly<{ selected: string; unselected: string | null }> {
    const icon = this.config.markerIcon;
    if (typeof icon === "string") {
      return { selected: icon, unselected: null };
    }
    return icon || CHECKBOX_MARKERS;
  }

  /** Whether any non-null id in the normalized selection currently resolves as unresolved. */
  get hasUnresolvedSelection(): boolean {
    const value = this.value;
    const values = [...makeArray(value as SelectId | SelectId[])];
    return this.#valueResolver.hasUnresolved(values);
  }

  /** Whether the source is server-backed (drives debouncing). */
  get isAsync(): boolean {
    return this.#args.fixed.isAsync;
  }

  /** Whether the source's latest answer arrived without a promise. */
  get answersSynchronously(): boolean {
    return this.#paged?.answersSynchronously() ?? true;
  }

  /**
   * How long a filter change waits before the list asks the source, in milliseconds. Only a
   * server source waits: a client source filters at once, even when given `debounce`, so its rows
   * always answer the typed search. A server source defaults to the input delay when its loader
   * last answered with a promise, and `debounce` overrides that. An empty search never waits:
   * clearing the search ends the typing, so there is nothing to wait for.
   */
  get filterDebounceDelay(): number {
    if (!this.isAsync || this.#state.filter === "") {
      return 0;
    }
    const debounce = this.#args.live.debounce ?? !this.answersSynchronously;
    return debounce === true ? INPUT_DELAY : debounce || 0;
  }

  /** The minimum filter length before the list searches (`0` = no minimum). */
  get minChars(): number {
    return this.#args.minChars;
  }

  /**
   * Whether the current query is shorter than {@link minChars} — the "keep typing" state, in
   * which the list should not search. Reads the filter reactively, so the component's gate
   * re-evaluates as the user types. An empty query counts as below the threshold: with a
   * minimum set, opening should prompt for input, not load (and then hide) the whole list.
   */
  get belowMinChars(): boolean {
    return this.remainingMinChars > 0;
  }

  /** How many more characters are needed to reach {@link minChars} (reactive). */
  get remainingMinChars(): number {
    return Math.max(0, this.#args.minChars - this.#state.filter.length);
  }

  /** The multi-select selection cap, or `null` when uncapped (always `null` for single). */
  get maximum(): number | null {
    return this.#args.maximum;
  }

  /** The advisory multi-select minimum (`0` = none, and always `0` for single). */
  get minimum(): number {
    return this.#args.minimum;
  }

  /**
   * Whether the selection has reached {@link maximum}. At the cap no further record can be
   * added, every unselected ordinary option reports itself disabled, and no create row is offered.
   */
  get atMaximum(): boolean {
    const maximum = this.#args.maximum;
    return maximum != null && this.selectedCount >= maximum;
  }

  /** Whether the selection is still short of the advisory {@link minimum}. */
  get belowMinimum(): boolean {
    const minimum = this.#args.minimum;
    return minimum > 0 && this.selectedCount < minimum;
  }

  /**
   * The held count the limits are measured against: every held id, deduped. A nullish entry
   * counts like any other — it still resolves to a displayed, removable chip, so excluding it
   * would let the visible selection exceed the cap, and the user can always reclaim its slot by
   * removing that chip.
   */
  get selectedCount(): number {
    return this.#heldValues.length;
  }

  /** How many more records may still be added, or `undefined` when uncapped. */
  get remaining(): number | undefined {
    const maximum = this.#args.maximum;
    return maximum == null
      ? undefined
      : Math.max(0, maximum - this.selectedCount);
  }

  /**
   * Whether a held value can be removed: one that isn't locked, in a select that may be emptied.
   */
  get hasRemovableValue(): boolean {
    if (this.#keepsValue) {
      return false;
    }
    if (!this.#args.multiple) {
      return this.hasValue;
    }
    return this.#heldValues.some((value) => !this.isLockedValue(value));
  }

  /**
   * Whether the field must always hold its single value (`"never"`); never true for multi-select.
   */
  get #keepsValue(): boolean {
    return this.config.clearMode === "never" && !this.multiple;
  }

  /** Whether the field says it is required; an announcement only. */
  get ariaRequired(): boolean {
    return !!this.config.ariaRequired;
  }

  /** Whether this is a multi-select. */
  get multiple(): boolean {
    return this.#args.multiple;
  }

  /** The recipe or family name captured at construction. */
  get kind(): string | undefined {
    return this.#args.fixed.kind;
  }

  /** The call-site name captured at construction. */
  get identifier(): string | undefined {
    return this.#args.fixed.identifier;
  }

  /** The live handle for action rows and content, config, load, and change extensions. */
  get control(): SelectControl {
    return this.#control;
  }

  /** Whether asynchronous update work is in flight. */
  get pending(): boolean {
    return this.#selectionUpdates.pending;
  }

  /**
   * The list `DAsyncContent`'s context. Its identity changes with the filter, reload nonce,
   * reveal cursor or local options, which makes the list re-fetch. `options` is read here so a
   * changed client source restarts the list even on the debounced path.
   */
  @cached
  get loadContext(): {
    filter: string;
    nonce: number;
    reveal: number;
    options: readonly SelectOption[];
  } {
    return {
      filter: this.#state.filter,
      nonce: this.#state.nonce,
      reveal: this.#paged?.revealToken() ?? 0,
      options: this.#paged ? [] : this.#localOptions(),
    };
  }

  /**
   * The client list the current query displays, before content steps run. Deriving this is the
   * engine's job, so it is exposed rather than recomputed by each caller, and it is `@cached` so
   * `total` and the list share one filter pass per render. Empty for a server source.
   */
  @cached
  get filteredOptions(): readonly SelectOption[] {
    // Copied and frozen: `@cached` hands the same array to every reader in the render.
    return Object.freeze([
      ...filterLocal(
        this.#args,
        this.#state.filter,
        (option) => this.#authorityRecordOf(option),
        this.#localOptions()
      ),
    ]);
  }

  /** Whether the current source can fetch another page within any configured ceiling. */
  get canRevealMore(): boolean {
    return this.#paged?.canRevealMore() ?? false;
  }

  /** Whether rendering stopped at the cap while the source still has more results. */
  get atCapWithMore(): boolean {
    return this.#paged?.atCapWithMore() ?? false;
  }

  /**
   * The result count when knowable: the reported `total` while more can load, the loaded count
   * once the source is complete. Unavailable after consecutive reveals add no visible rows. Zero
   * below `@minChars`, where only the hint shows.
   */
  get total(): number | undefined {
    if (this.belowMinChars) {
      return 0;
    }
    return this.#paged ? this.#paged.total() : this.filteredOptions.length;
  }

  /**
   * How many source options the list shows, up to `@maxLoaded`, excluding extra options and the
   * create row, so `total - loadedCount` is how many more. Correct even while the list is
   * unmounted, and zero below `@minChars`.
   */
  get loadedCount(): number {
    if (this.belowMinChars) {
      return 0;
    }
    return this.#paged ? this.#paged.shownCount() : (this.total ?? 0);
  }

  /**
   * Whether a server source owes the list its current page: the first page, a new query, a
   * `reload()` or a reveal, from the moment it is due until it is answered or fails. An aborted
   * request leaves the page owed, so the next request asks for it again.
   *
   * Derived from tracked state, so a reader that already read it still sees it turn on.
   */
  get serverPending(): boolean {
    // Nothing loads for a search below `minChars`, so none is pending.
    return !this.belowMinChars && (this.#paged?.pending() ?? false);
  }

  /**
   * Whether a server source is loading rows that replace another source's: after a changed
   * `@loadContext`, or when a loader that answered synchronously answers with a promise. The rows
   * on screen stay until the loading delay, so a fast answer replaces them in one step, but they
   * don't answer the query and can't be picked.
   */
  get replacingRows(): boolean {
    return this.serverPending && (this.#paged?.replacesRows() ?? false);
  }

  /**
   * Whether the in-flight load is fetching more rows for the query already on screen rather
   * than replacing them for a new one. Both retain the old rows, so only this tells them apart.
   */
  get serverRevealPending(): boolean {
    return this.#paged?.revealPending() ?? false;
  }

  /**
   * Whether the results for the typed query are still on their way: a new query or a reload,
   * not a reveal, which keeps the rows on screen correct. Enter waits for them.
   */
  get awaitingQueryResults(): boolean {
    return this.serverPending && !this.serverRevealPending;
  }

  /** Whether the select offers to create what is typed. A dynamic gate may still refuse a query. */
  get creates(): boolean {
    return !!this.#args.live.allowCreate && !!this.#args.live.createOption;
  }

  /** The held ids, deduped and frozen. */
  get #heldValues(): readonly SelectId[] {
    return getValue(this.#valueArray)!;
  }

  /** The keys of the held ids. */
  get #heldKeys(): ReadonlySet<string | null> {
    return getValue(this.#selectedKeys)!;
  }

  get #lockedKeys(): ReadonlySet<string | null> {
    const { keys, problem } = getValue(this.#lockedKeyCheck)!;
    assert(problem ?? "", !problem);
    return keys;
  }

  /**
   * Notes a search edit by the user, which cancels a waiting update. The host's own clears and
   * reloads are not edits.
   */
  noteSearchEdit(): void {
    this.#selectionUpdates.supersede();
  }

  /** Whether a held id is locked, matching by key; an unheld id never is. */
  isLockedValue(value: SelectId): boolean {
    return this.#lockedKeys.has(this.#args.valueKey(value));
  }

  /** Every id in `previous` that `next` no longer holds, matching by key, in held order. */
  removedValues(
    previous: readonly SelectId[],
    next: readonly SelectId[]
  ): SelectId[] {
    const nextKeys = new Set(next.map((value) => this.#args.valueKey(value)));
    return previous.filter(
      (value) => !nextKeys.has(this.#args.valueKey(value))
    );
  }

  /** Finds the first value added and removed between two selections, compared by key. */
  diffValues(
    previous: SelectId[],
    next: SelectId[]
  ): {
    added: SelectId | undefined;
    removed: SelectId | undefined;
  } {
    const keyOf = (value: SelectId) => this.#args.valueKey(value);
    const previousKeys = new Set(previous.map(keyOf));
    const nextKeys = new Set(next.map(keyOf));
    return Object.freeze({
      added: next.find((value) => !previousKeys.has(keyOf(value))),
      removed: previous.find((value) => !nextKeys.has(keyOf(value))),
    });
  }

  /**
   * Renders a text from the resolved config: every layer, then the recipe's wrapper. Call it
   * where the text is drawn or spoken, so a text that reads live recipe state stays current.
   *
   * @param key - The text's key.
   * @param values - The values its translation interpolates.
   * @returns The text; `""` means the place shows nothing.
   */
  @bind
  text(key: string, values?: object): string {
    return renderSelectText(this.config, key, values);
  }

  /**
   * Whether a record or option is currently selected, comparing its record's `valueField` id
   * against the controlled value. The none option is selected while nothing is held.
   */
  @bind
  isSelected(entry: SelectOptionLike): boolean {
    // The none option stands in for the empty selection, so it reads as selected exactly when
    // nothing else is. Single-select only, and resolved before the key lookup — its value is
    // `null`, which the comparison below would otherwise reject as unselectable.
    if (optionOf(entry)?.none && !this.#args.multiple) {
      return !this.hasValue;
    }
    const key = this.#args.valueKey(this.#args.recordValue(entryRecord(entry)));
    if (key == null) {
      return false;
    }
    return this.#args.multiple
      ? this.#heldKeys.has(key)
      : this.#args.valueKey(this.value) === key;
  }

  /**
   * The async-data function for the list `DAsyncContent`. Returns the whole local list, which
   * the query narrows when rows are built, or every server row loaded so far, which
   * {@link listInputs} caps.
   *
   * @param _context - Reactivity trigger only; unused.
   * @param opts - The page request.
   * @param settle - Awaited after a server page answers and before it is stored, so the page
   * lands later, as from a slower server.
   * @returns Options, or a promise of options.
   */
  @bind
  loadOptions(
    _context: unknown,
    opts: SelectLoadRequest = {},
    settle?: () => Promise<void> | undefined
  ): SelectOption[] | Promise<SelectOption[]> {
    if (DEBUG) {
      this.#warnDualSource();
    }
    // A client list hands back every option; the query narrows them when rows are built.
    return (
      this.#paged?.rows(opts, settle) ??
      (this.#localOptions() as SelectOption[])
    );
  }

  /**
   * The options a list shows for a loaded snapshot: a client list narrowed by the query it was
   * loaded for, and a server list cut to `@maxLoaded`. The cap applies here, never while a page
   * loads, so changing it needs no request.
   *
   * @param options - The loaded options.
   * @param filter - The query they were loaded for.
   */
  @bind
  listInputs(
    options: readonly SelectOption[],
    filter: string
  ): readonly SelectOption[] {
    if (this.#args.fixed.isAsync) {
      const maxLoaded = this.#maxLoaded();
      return maxLoaded == null || options.length <= maxLoaded
        ? options
        : options.slice(0, maxLoaded);
    }
    if (filter === this.#state.filter && options === this.#localOptions()) {
      return this.filteredOptions;
    }
    return filterLocal(
      this.#args,
      filter,
      (option) => this.#authorityRecordOf(option),
      options
    );
  }

  /**
   * Requests another page when the source can reveal one.
   *
   * @returns Whether the reveal cursor advanced.
   */
  @bind
  revealMore(): boolean {
    return this.#paged?.revealMore() ?? false;
  }

  /**
   * Builds the rendered rows from the source's options: applies content extensions, groups
   * the options, and adds the extra and create options.
   *
   * @param options - The options the source resolved; a bare record is an option with no settings.
   * @param filter - The query the options were loaded for. The create, held-first and end
   *   options follow it; content steps, extras and the none row follow the live query.
   * @returns The frozen rows to render.
   */
  @bind
  buildRows(
    options: readonly SelectOptionLike[] = [],
    filter = this.filter
  ): readonly SelectRow[] {
    // The source's options arrive wrapped and unique; only a bare record still needs wrapping,
    // so a growing list is never re-keyed on every build.
    return this.#listComposer.buildRows(
      options.map((entry) => this.#args.wrapEntry(entry)),
      filter
    );
  }

  /**
   * The held records as the trigger and chips list them, with no presentation; read each one's
   * resolved option through {@link heldOption}.
   *
   * @param records - The held records.
   */
  @bind
  describeRecords(records: SelectRecord[]): readonly SelectHeldRow[] {
    return this.#listComposer.describeRecords(records);
  }

  /**
   * Resolves a value to its display record(s) for the trigger `DAsyncContent`: synchronously when
   * every id is known, otherwise a promise. An id that can't resolve maps to a fallback; only an
   * empty value gives `undefined`. While an update is pending, returns its `done` promise.
   *
   * @param value - The value (an id, or an array of ids).
   * @param opts - The load request, with its abort signal.
   */
  @bind
  resolveSelection(
    value: SelectValue,
    opts: SelectLoadRequest = {}
  ):
    | SelectRecord
    | SelectRecord[]
    | Promise<SelectRecord>
    | Promise<SelectRecord[]>
    | Promise<void>
    | undefined {
    return (
      this.#selectionUpdates.done ??
      this.#valueResolver.resolveSelection(value, opts)
    );
  }

  /**
   * The record a single select's trigger shows for its value: {@link resolveSelection} narrowed to
   * the single form.
   *
   * @param value - The single value.
   * @param opts - The load request, with its abort signal.
   * @returns The record, a promise of it, or `undefined` for an empty value.
   */
  @bind
  resolveHeldRecord(
    value: SelectValue,
    opts?: SelectLoadRequest
  ): SelectRecord | Promise<SelectRecord | undefined> | undefined {
    return this.resolveSelection(value, opts) as
      | SelectRecord
      | Promise<SelectRecord | undefined>
      | undefined;
  }

  /**
   * The rows the chips, the strip and the held-labels description list for a value, one per held
   * id, whether the select is single or multiple.
   *
   * @param value - The value (an id, or an array of ids).
   * @param opts - The load request, with its abort signal.
   * @returns The rows, a promise of them, or `undefined` for an empty value.
   */
  @bind
  resolveHeldRows(
    value: SelectValue,
    opts?: SelectLoadRequest
  ):
    | readonly SelectHeldRow[]
    | Promise<readonly SelectHeldRow[] | undefined>
    | undefined {
    const resolved = this.resolveSelection(value, opts);
    if (resolved == null) {
      return undefined;
    }
    const describe = (records: SelectRecord | SelectRecord[]) =>
      this.describeRecords(makeArray(records));
    if (resolved instanceof Promise) {
      return (resolved as Promise<SelectRecord | SelectRecord[] | void>).then(
        (records) => (records ? describe(records) : undefined)
      );
    }
    return describe(resolved);
  }

  /**
   * The record to display for a single value without awaiting — including the unresolved
   * fallback once an attempt has failed, so a trigger can tell "failed" (render the
   * fallback) from "still resolving" (`undefined`, render nothing).
   *
   * @param value - The single value; an array or `null` yields `undefined`.
   */
  resolveSingleSync(value: SelectValue): SelectRecord | undefined {
    return this.#valueResolver.resolveSingleSync(value);
  }

  /**
   * The resolved option a view shows for a value key: the key-scope record with every source's
   * settings merged. `undefined` when no source knows the key and the view brought no input.
   *
   * @param key - A normalized key, as {@link SelectArgsView#valueKey} returns.
   * @param view - The surface asking.
   */
  resolvedOptionFor(
    key: string,
    view: ResolvedOptionView
  ): SelectResolvedOption | undefined {
    if (!this.#valueResolver.recordForView(key, view.input)) {
      return undefined;
    }
    return this.#resolved.resolvedOptionFor(key, view);
  }

  /**
   * The resolved option the held surfaces show for a held record: the key's record, with what every
   * source knows merged, and the held view's options outranking the rest. The record passed is the
   * floor when nothing else knows its key.
   *
   * @param record - A held record, resolved or not.
   */
  @bind
  heldOption(record: SelectRecord): SelectResolvedOption {
    const held = this.#heldKeys;
    if (held !== this.#memoHeldKeys) {
      // Keys the value let go, and keys looked up while not held, stop keeping an option.
      this.#memoHeldKeys = held;
      this.#resolved.pruneHeld(held);
    }
    const key = this.#args.valueKey(this.#args.recordValue(record));
    if (key == null) {
      return this.#resolved.rowOption(selectOption(record));
    }
    // A key the value does not hold yet, such as a pick being announced, is composed on demand.
    const input =
      getValue(this.#heldView)?.get(key) ??
      this.#atRest([
        this.#heldInput(this.#args.recordValue(record)) ?? selectOption(record),
      ]).get(key) ??
      record;
    return this.#resolved.resolvedOptionFor(key, { kind: "held", input });
  }

  /**
   * Tells the engine no list is shown, because it closed or its listbox unmounted, so a pick is
   * judged at rest again rather than by rows the reader can no longer see.
   */
  @bind
  listHidden(): void {
    this.#resolved.forgetListInputs();
    this.#listComposer.listHidden();
  }

  /** The record's raw label field. */
  getRecordLabel(record: SelectRecord | null | undefined): string {
    return selectRecordLabel(record, this.#args.labelField);
  }

  /**
   * The text that stands for a held record on every surface: the trigger, chips, the typeahead
   * input, the accessible names built from them, and announcements. An unresolved record named by
   * `createUnresolvedRecord` keeps that name, which already explains itself; the default fallback
   * reads as an unknown record with its id, since nothing more is known about it.
   *
   * @param record - The held record, resolved or not.
   * @returns The label to show and announce.
   */
  @bind
  getSelectionLabel(record: SelectRecord | null | undefined): string {
    return record ? this.heldOption(record).label : "";
  }

  /** The resolved label of a single held id, or `""` for none. Never starts a request. */
  getSingleSelectionLabel(value: SelectValue): string {
    if (value == null || Array.isArray(value)) {
      return "";
    }

    return this.getSelectionLabel(this.#valueResolver.resolveOneSync(value));
  }

  /**
   * The classes and title the extensions' attributes steps add to an option's element. Each
   * evaluation starts fresh so classes and titles cannot leak between options or renders.
   *
   * @param row - The option's rendered row.
   */
  @bind
  optionAttributes(row: SelectRow): SelectOptionAttributes {
    return this.#extensions.applyOptionAttributes({
      option: row.option,
      record: row.record,
      selected: row.flags.selected,
      disabled: row.flags.disabled,
      ...this.#extensionContext(),
    });
  }

  /**
   * Whether a record is the engine's fallback for a held value that could not be resolved. Only
   * the engine's own copies are; no field on a record can make it one.
   *
   * @param record - The record to test.
   */
  @bind
  isUnresolvedRecord(record: SelectRecord): boolean {
    return this.#valueResolver.isUnresolvedRecord(record);
  }

  /**
   * Sets the filter term (re-runs the list search).
   *
   * @param term - The new filter.
   * @param opts - `listShown`: the list is on screen and will render the new query. A loader
   *   that answers synchronously is then asked at once, so the list draws its answer in one
   *   pass instead of the previous query's rows first. So is any loader when the search is
   *   cleared, since an empty search is never debounced and may be the one it answers at once.
   */
  @bind
  setFilter(term: string, opts: { listShown?: boolean } = {}): void {
    const filter = term ?? "";
    if (filter === this.#state.filter) {
      return;
    }

    this.#paged?.reset();
    this.#valueResolver.pruneUnheld();
    this.#state.filter = filter;
    if (
      opts.listShown &&
      !this.belowMinChars &&
      (this.answersSynchronously || filter === "") &&
      this.filterDebounceDelay === 0
    ) {
      this.#paged?.loadNow();
    }
  }

  /**
   * Activates an option: runs its `onSelect` if it is an action (which never becomes a value
   * and does not close the overlay), otherwise toggles its record. Does nothing while the rows
   * on screen are being replaced, as they may not be valid any more.
   */
  @bind
  activate(entry: SelectOptionLike): void {
    if (this.replacingRows) {
      return;
    }
    const option = optionOf(entry);
    if (option?.action) {
      option.settings.onSelect!(option.record, this.#control);
      return;
    }
    this.toggle(entry);
  }

  /**
   * Toggles a record: for multi, selects or deselects; for single, selects it.
   */
  @bind
  toggle(entry: SelectOptionLike): void {
    if (this.#args.locked) {
      return;
    }
    if (this.#args.multiple && this.isSelected(entry)) {
      this.deselect(entry);
    } else {
      this.select(entry);
    }
  }

  /**
   * Selects a record: caches it for synchronous display, computes the next value, and emits
   * `onChange`. An option passed instead is honoured: a disabled one selects nothing, and an
   * action can't be selected. For single-select it also requests the overlay to close. Never
   * mutates the value — the parent does, via `onChange`.
   */
  @bind
  select(entry: SelectOptionLike, origin?: SelectionOrigin): void {
    const option = optionOf(entry);
    assert(
      "DSelect: an action option runs its `onSelect` when picked; it can't be selected as a value.",
      !option?.action
    );
    // Production builds strip the assertion.
    if (option?.action) {
      return;
    }
    this.#selectionUpdates.handleIntent(origin);
    if (this.#args.locked) {
      return;
    }
    const record = entryRecord(entry);
    if (this.isSelected(entry)) {
      const held =
        this.#valueResolver.resolveOneSync(this.#args.recordValue(record)) ??
        record;
      if (origin) {
        this.#args.hooks.onReconfirm?.(held, origin);
      }
      this.#report(
        this.#args.live.onSelect,
        [this.#args.recordValue(record)],
        () => held
      );
      // A re-pick emits nothing but still closes, so Enter on the restored cursor is not inert.
      if (!this.#args.multiple) {
        this.#args.hooks.requestClose?.();
      }
      return;
    }
    // A held value can still be re-confirmed and deselected; only adding it is refused.
    if (this.#isRefusedPick(entry)) {
      return;
    }
    // Rejects additions only. `selectMany` applies the same cap through `remaining`.
    if (this.atMaximum) {
      return;
    }
    const pick = this.#pickOf(entry);
    if (this.#args.multiple) {
      this.#emitChange(
        [...this.#heldValues, this.#args.recordValue(pick.record)],
        origin,
        undefined,
        [pick]
      );
    } else if (
      this.#emitChange(this.#args.recordValue(pick.record), origin, undefined, [
        pick,
      ])
    ) {
      this.#args.hooks.requestClose?.();
    }
  }

  /**
   * Adds eligible entries with one middleware run and emit, up to the remaining capacity.
   * Skips held, duplicate, disabled, action and structural options. Single-select picks the
   * first new eligible one. Even an empty batch supersedes older update intent.
   */
  @bind
  selectMany(
    entries: readonly SelectOptionLike[],
    origin?: SelectionOrigin
  ): void {
    this.#selectionUpdates.handleIntent(origin);
    if (this.#args.locked) {
      return;
    }

    const seen = new Set<string>();
    const additions: StagedPick[] = [];
    // Held values picked again, staged with their records so the emitted value keeps one type.
    const repicks: StagedPick[] = [];
    // Every distinct key picked, held ones included, in the order given.
    const picked: SelectId[] = [];
    let held = 0;
    let limit = 0;
    const remaining = this.remaining;
    for (const entry of entries) {
      if (!isPickable(optionOf(entry))) {
        continue;
      }
      const record = entryRecord(entry);
      const key = this.#args.valueKey(this.#args.recordValue(record));
      if (key == null) {
        continue;
      }
      if (this.isSelected(record) || seen.has(key)) {
        held++;
        if (!seen.has(key)) {
          seen.add(key);
          picked.push(this.#args.recordValue(record));
          repicks.push(this.#pickOf(entry));
        }
        continue;
      }
      // Refused before its key is claimed, so a later eligible input for the key still counts.
      if (this.#isRefusedPick(entry)) {
        continue;
      }
      seen.add(key);
      if (!this.#args.multiple) {
        this.select(entry, origin);
        return;
      }
      if (remaining !== undefined && additions.length >= remaining) {
        limit++;
        continue;
      }
      const pick = this.#pickOf(entry);
      additions.push(pick);
      picked.push(this.#args.recordValue(pick.record));
    }
    if (additions.length === 0) {
      this.#report(this.#args.live.onSelect, picked, (value) =>
        this.#valueResolver.resolveOneSync(value)
      );
      if (held + limit > 0) {
        this.#args.hooks.onBulkUnchanged?.({ held, limit });
      }
      return;
    }
    this.#emitChange(
      [
        ...this.#heldValues,
        ...additions.map((pick) => this.#args.recordValue(pick.record)),
      ],
      {
        ...(origin ?? { programmatic: true }),
        bulk: { added: additions.length, held, limit },
      },
      undefined,
      [...additions, ...repicks],
      picked
    );
  }

  /**
   * Removes a record from the selection (emits the next value).
   */
  @bind
  deselect(entry: SelectOptionLike, origin?: SelectionOrigin): void {
    this.#selectionUpdates.handleIntent(origin);
    if (this.#args.locked) {
      return;
    }
    if (!this.#args.multiple) {
      // Removing a value that isn't held is no change, and "never" keeps the held one.
      if (this.isSelected(entry) && !this.#keepsValue) {
        this.#emitChange(null, origin);
      }
      return;
    }
    const value = this.#args.recordValue(entryRecord(entry));
    const key = this.#args.valueKey(value);
    // Compared by key rather than through `isSelected`, so a held null entry can be removed.
    if (
      this.isLockedValue(value) ||
      !this.#heldValues.some((held) => this.#args.valueKey(held) === key)
    ) {
      return;
    }
    this.#emitChange(
      this.#heldValues.filter((v) => this.#args.valueKey(v) !== key),
      origin
    );
  }

  /** Removes the last held value from a multi-select selection. */
  @bind
  deselectLast(origin?: SelectionOrigin): void {
    this.#selectionUpdates.handleIntent(origin);
    if (this.#args.locked || !this.#args.multiple) {
      return;
    }
    const values = this.#heldValues;
    if (values.length === 0 || this.isLockedValue(values.at(-1))) {
      return;
    }
    this.#emitChange(values.slice(0, -1), origin);
  }

  /** Clears the selection down to its locked values; does nothing when only those are held. */
  @bind
  clear(origin?: SelectionOrigin): void {
    this.#selectionUpdates.handleIntent(origin);
    if (this.#args.locked) {
      return;
    }
    if (!this.hasValue) {
      return;
    }
    if (!this.#args.multiple) {
      if (!this.#keepsValue) {
        this.#emitChange(null, origin, "clear");
      }
      return;
    }
    const values = this.#heldValues;
    const kept = values.filter((value) => this.isLockedValue(value));
    if (kept.length === values.length) {
      return;
    }
    this.#emitChange(kept, origin, "clear");
  }

  /** Revokes update authority when newer interaction intent takes over. */
  supersedeUpdate(): void {
    this.#selectionUpdates.supersede();
  }

  /**
   * Runs event-time work with a scope owned by this update.
   *
   * @param work - The update's work.
   */
  update(
    work: (scope: SelectUpdateScope) => void | Promise<void>
  ): Promise<void> {
    return this.#selectionUpdates.update(work);
  }

  /**
   * Captures the load context, for work that must not apply under other loader inputs.
   *
   * @returns A check that tells whether the load context still equals the captured one.
   */
  captureLoadContext(): () => boolean {
    const snapshot = this.#contextSnapshot();
    return () => !this.#contextChangedSince(snapshot);
  }

  /**
   * The paste parser a multi-select uses when the call site passes none. Two or more
   * `|`-separated names are matched against the options the source knows, by value or by label
   * ignoring case, and a name with no option is created where creation is allowed. A name that
   * matches a disabled or action option adds nothing. Anything else is left to the browser.
   *
   * @param text - The pasted plain text.
   */
  @bind
  parsePaste(text: string): SelectOption[] | null {
    const names = text
      .split("|")
      .map((name) => name.trim())
      .filter(Boolean);
    if (names.length < 2) {
      return null;
    }
    const args = this.#args;
    const candidates = this.#pasteCandidates();
    const records = candidates.map(({ record }) => record);
    const allowCreate = args.live.allowCreate;
    return names
      .map((name) => {
        const term = name.toLowerCase();
        const nameKey = args.valueKey(name);
        const match =
          candidates.find(({ key }) => key === nameKey) ??
          candidates.find(({ label }) => label.toLowerCase() === term);
        if (match) {
          return match.option;
        }
        const creates =
          typeof allowCreate === "function"
            ? allowCreate(name, records, this.config)
            : !!allowCreate;
        return creates && args.live.createOption
          ? args.wrapEntry(args.live.createOption(name, this.config))
          : undefined;
      })
      .filter(
        (option): option is SelectOption =>
          option !== undefined && !option.disabled && !option.action
      );
  }

  /**
   * Resets the source and forces a re-fetch even when the filter is unchanged. Also
   * drops failed value-resolution fallbacks so they are attempted again; successful records
   * stay cached.
   */
  @bind
  reload(request?: SelectReloadRequest): void {
    this.#valueResolver.evictUnresolved();
    this.#reloadList();
    this.#immediateQueryKey = request?.immediate ? this.queryKey : null;
  }

  /**
   * Checks live loader inputs at event time; never call during render. A changed input reloads
   * even when the query has changed since the last request, as a pick that clears it does.
   */
  reloadIfContextChanged(): void {
    const snapshot = this.#requestLoadContext;
    if (isDestroying(this) || !snapshot) {
      return;
    }
    if (this.#contextChangedSince(snapshot)) {
      this.#reloadList({ contextChanged: true });
    }
  }

  /**
   * Asks the overlay to close (wired by the component). Used by action records.
   */
  @bind
  requestClose(): void {
    this.#args.hooks.requestClose?.();
  }

  /**
   * Whether this fallback came from `createUnresolvedRecord` rather than the built-in bare-id
   * default. Lets a trigger that can only render a string decide whether to append its own
   * "unavailable" wording: a named fallback ("Topic #123") already reads as one, a bare id
   * does not. Identity-based, so a builder that throws — caught, yielding the default — is
   * correctly reported as NOT custom.
   *
   * @param record - The record to test; only meaningful for an unresolved fallback.
   */
  #isCustomUnresolvedRecord(record: SelectRecord): boolean {
    return this.#valueResolver.isCustomUnresolvedRecord(record);
  }

  /**
   * One input per held key, over the key's record, through native content and the extras at rest.
   */
  #composeHeldView(): Map<string, SelectOption> {
    const inputs: SelectOption[] = [];
    for (const value of this.#heldValues) {
      const input = this.#heldInput(value);
      if (input) {
        inputs.push(input);
      }
    }
    return this.#atRest(inputs);
  }

  /**
   * The at-rest input for a value: its listed option over the key's record, the record alone
   * when it is not listed, or nothing when no record is known.
   */
  #heldInput(value: SelectId): SelectOption | undefined {
    const key = this.#args.valueKey(value);
    const record =
      key == null ? undefined : this.#valueResolver.resolveOneSync(value);
    if (!record) {
      return undefined;
    }
    const listed = this.#args.fixed.isAsync
      ? undefined
      : this.#args.findOption(this.#localOptions(), key!);
    return listed?.record === record
      ? listed
      : selectOption(record, listed?.settings);
  }

  /**
   * Whether picking an entry is refused: the key's merged resolved option is disabled, or the entry
   * is the bare record of an action the list shows. An action is matched by its record, since a
   * value may share its id. The view tier is the row the list shows for the key while a list is
   * shown, and the key's known option at rest otherwise; then `@valueRecords`, the entry itself at
   * pick tier, and the matching answer.
   */
  #isRefusedPick(entry: SelectOptionLike): boolean {
    const record = recordOf(entry) as SelectRecord;
    const key = this.#args.valueKey(this.#args.recordValue(record));
    if (key == null) {
      return !!mergeContributions({ pick: entry }).disabled;
    }
    const ledger = this.#valueResolver.realRecordFor(key) ?? record;
    const view =
      this.#resolved.listInput(key) ??
      this.#atRest([
        this.#args.findOption(this.#knownOptions(), key) ??
          selectOption(ledger),
      ]).get(key);
    const listed = view && optionOf(view);
    if (listed?.action && listed.record === record && !optionOf(entry)) {
      return true;
    }
    return !!mergeContributions({
      view,
      valueRecords: this.#args.valueRecordEntryFor(key),
      pick: entry,
      answer: this.#valueResolver.answerFor(key, ledger),
    }).disabled;
  }

  /** The held keys `@lockedValues` locks. Its problems are worded only in development. */
  #checkLockedKeys(): LockedKeys {
    const locked = this.#args.live.lockedValues;
    if (locked == null) {
      return NO_LOCKED_KEYS;
    }
    if (!Array.isArray(locked)) {
      return {
        ...NO_LOCKED_KEYS,
        problem: DEBUG
          ? "DSelect: `@lockedValues` must be an array of held ids."
          : undefined,
      };
    }
    if (locked.length === 0) {
      return NO_LOCKED_KEYS;
    }
    if (!this.#args.multiple) {
      return {
        ...NO_LOCKED_KEYS,
        problem: DEBUG
          ? "DSelect: `@lockedValues` needs `@multiple`."
          : undefined,
      };
    }
    const held = this.#heldKeys;
    const keys = new Set<string | null>();
    const unheld: SelectId[] = [];
    for (const value of locked as SelectId[]) {
      const key = this.#args.valueKey(value);
      if (held.has(key)) {
        keys.add(key);
      } else {
        unheld.push(value);
      }
    }
    return {
      keys,
      problem:
        DEBUG && unheld.length > 0
          ? `DSelect: the locked value "${String(unheld[0])}" is not in \`@value\`. ` +
            "`@lockedValues` must be a subset of `@value`."
          : undefined,
    };
  }

  /**
   * Emits the next value plus the best-effort resolved record(s) for it. Controlled: the engine
   * never stores the value; the parent applies `nextValue` to `@value`. Returns whether the
   * change went through, as a change extension or a superseded update can drop it.
   */
  #emitChange(
    rawNextValue: SelectValue,
    origin?: SelectionOrigin,
    reason?: "clear",
    picks: readonly StagedPick[] = [],
    picked: readonly SelectId[] = picks.map((pick) =>
      this.#args.recordValue(pick.record)
    )
  ): boolean {
    const staged = new Map(picks.map((pick) => [pick.key, pick.record]));
    const lookUp = (value: SelectId) => {
      const key = this.#args.valueKey(value);
      return (
        (key != null ? staged.get(key) : undefined) ??
        this.#valueResolver.resolveOneSync(value)
      );
    };
    // Coerce ids to their source record's native type up front, so the payload and the change
    // extension context emit one consistent, single-typed value rather than a
    // parent/URL-typed held id mixed with a freshly-picked native one.
    const nextValue = this.#coerceValue(rawNextValue, lookUp);
    const records = this.#recordsFor(nextValue, lookUp);
    const payload = this.#args.multiple ? records : (records[0] ?? null);
    const context = {
      value: nextValue,
      records: payload,
      ...this.#changeContext(),
    };

    let emitted = false;
    this.#extensions.runChange(() => {
      // Programmatic writes reach this without a removal action, so locks are checked here.
      if (
        !this.#dropsLockedValue(nextValue) &&
        this.#selectionUpdates.prepareEmit(origin, nextValue)
      ) {
        emitted = true;
        const removed = this.removedValues(
          makeArray(this.value) as SelectId[],
          makeArray(nextValue) as SelectId[]
        );
        this.#valueResolver.stage(picks);
        this.#args.hooks.onChange?.(nextValue, payload, {
          origin,
          reason,
          config: context.config,
        });
        const change = { reason, config: context.config };
        this.#report(this.#args.live.onDeselect, removed, lookUp, change);
        this.#report(this.#args.live.onSelect, picked, lookUp, change);
      }
    }, context);
    return emitted;
  }

  /** What change middleware and selection callbacks receive besides the value and records. */
  #changeContext(): Omit<SelectChangeContext, "value" | "records"> {
    return { ...this.#extensionContext(), control: this.#control };
  }

  /** A pick of an entry: the authoritative record for its key when one exists, else its own. */
  #pickOf(entry: SelectOptionLike): StagedPick {
    const record = entryRecord(entry);
    const key = this.#args.valueKey(this.#args.recordValue(record))!;
    return {
      key,
      record:
        (key != null && this.#valueResolver.authorityRecord(key)) || record,
      input: this.#listComposer.pickInput(entry),
    };
  }

  #dropsLockedValue(nextValue: SelectValue): boolean {
    const locked = this.#lockedKeys;
    if (locked.size === 0) {
      return false;
    }
    const nextKeys = new Set(
      (makeArray(nextValue) as SelectId[]).map((value) =>
        this.#args.valueKey(value)
      )
    );
    return [...locked].some((key) => !nextKeys.has(key));
  }

  /**
   * Hands a selection callback its values and their records in the select's arity. A single
   * select reports nothing for `null`, which is no value. A re-pick has no `change`, so it
   * reads the live config.
   */
  #report(
    callback: SelectChangeHandler | undefined,
    values: readonly SelectId[],
    lookUp: (value: SelectId) => SelectRecord | undefined,
    change?: SelectChange
  ): void {
    change ??= { config: this.config };
    if (this.#args.multiple) {
      if (values.length > 0) {
        const next = this.#coerceValue(values, lookUp) as SelectId[];
        // Looked up even with no callback: the lookup also accepts picks the parent applied.
        const records = this.#recordsFor(next, lookUp);
        callback?.(next, records, change);
      }
    } else if (values[0] != null) {
      const record = lookUp(values[0]);
      // Typed like the record's value, as a multi-select's values are.
      const value = record ? this.#args.recordValue(record) : values[0];
      callback?.(value ?? values[0], record ?? null, change);
    }
  }

  /** The records known now for a value. Never async. */
  #recordsFor(
    value: SelectValue,
    lookUp: (value: SelectId) => SelectRecord | undefined
  ): SelectRecord[] {
    const values: SelectId[] =
      value == null
        ? []
        : this.#args.multiple
          ? (makeArray(value) as SelectId[])
          : [value];
    return values
      .map((v) => lookUp(v))
      .filter((record): record is SelectRecord => record != null);
  }

  /**
   * Multi-select only: re-emits each id in its record's native type, so a held string `"5"` and
   * a picked `3` never leave as a mixed-type array. An id with no known record passes through
   * unchanged. Matching is by string form, so coercion changes only the emitted type.
   */
  #coerceValue(
    value: SelectValue,
    lookUp: (value: SelectId) => SelectRecord | undefined
  ): SelectValue {
    if (!this.#args.multiple || value == null) {
      return value;
    }
    return (makeArray(value) as SelectId[]).map((id) => {
      const record = lookUp(id);
      return record ? this.#args.recordValue(record) : id;
    });
  }

  /** The inputs as they stand at rest, by key. */
  #atRest(inputs: SelectOption[]): Map<string, SelectOption> {
    if (!inputs.length) {
      return new Map();
    }
    return this.#listComposer.heldOptions(
      inputs,
      {
        filter: "",
        value: this.value,
        ...this.#extensionContext(),
        control: this.#atRestControl,
      },
      getValue(this.#extrasAtRest) ?? []
    );
  }

  /** `@maxLoaded` as a whole number of rows, or `undefined` for no cap. */
  #maxLoaded(): number | undefined {
    const maxLoaded = this.#args.live.maxLoaded;
    if (maxLoaded == null) {
      return undefined;
    }
    assert(
      `DSelect: \`@maxLoaded\` (${maxLoaded}) must be 1 or more. Leave it out for no cap.`,
      maxLoaded >= 1
    );
    return maxLoaded >= 1 ? Math.floor(maxLoaded) : undefined;
  }

  /** The client list, empty for a server source. */
  #localOptions(): readonly SelectOption[] {
    return getValue(this.#localInputs) ?? [];
  }

  /** The authoritative record an option's key stands for, or the option's own. */
  #authorityRecordOf(option: SelectOption): SelectRecord {
    const key = this.#args.valueKey(this.#args.recordValue(option.record));
    return (
      (key != null && this.#valueResolver.authorityRecord(key)) || option.record
    );
  }

  /**
   * What a paste can match: the options the list shows for the current query, as it shows them,
   * then every other option the source holds.
   */
  #pasteCandidates(): PasteCandidate[] {
    const known = this.#knownOptions();
    const shown = this.listInputs(known, this.filter);
    const candidates = this.#listComposer.pasteOptions(shown);
    if (shown !== known) {
      const keys = new Set(candidates.map(({ resolved }) => resolved.key));
      candidates.push(
        ...this.#listComposer
          .pasteOptions(known)
          .filter(
            ({ resolved }) => resolved.key != null && !keys.has(resolved.key)
          )
      );
    }
    return candidates.map(({ option, resolved }) => ({
      option,
      key: resolved.key,
      label: resolved.label,
      record: resolved.record,
    }));
  }

  #contextChangedSince(snapshot: Readonly<Record<string, unknown>>): boolean {
    const context = this.#args.live.loadContext ?? {};
    const keys = Reflect.ownKeys(context);
    return (
      keys.length !== Reflect.ownKeys(snapshot).length ||
      keys.some(
        (key) =>
          !Object.hasOwn(snapshot, key) ||
          this.#contextEntryChanged(key, Reflect.get(context, key), snapshot)
      )
    );
  }

  #contextEntryChanged(
    key: PropertyKey,
    value: unknown,
    snapshot: Readonly<Record<string, unknown>>
  ): boolean {
    const before: unknown = Reflect.get(snapshot, key);
    if (!Array.isArray(before)) {
      return !Object.is(value, before);
    }
    return (
      !Array.isArray(value) ||
      value.length !== before.length ||
      value.some((element, index) => !Object.is(element, before[index]))
    );
  }

  /** The static names and live data shared by select extensions. */
  #extensionContext(): SelectResolvedContext {
    return {
      kind: this.kind,
      identifier: this.identifier,
      kindContext: this.#args.kindContext,
      instanceContext: this.#args.instanceContext,
      multiple: this.multiple,
      config: this.config,
    };
  }

  /** Reloads only the list, preserving held-value fallbacks and pending update authority. */
  #reloadList(opts: { contextChanged?: boolean } = {}): void {
    this.#args.hooks.onReloadList?.();
    this.#paged?.reset(opts);
    this.#valueResolver.pruneUnheld();
    this.#state.nonce++;
  }

  /** The options the source holds now: the pages received so far, or the whole client list. */
  #knownOptions(): readonly SelectOption[] {
    return this.#paged?.knownOptions() ?? this.#localOptions();
  }

  /**
   * The load context as it is now. Arrays are copied: a caller editing one in place must not change
   * a request already made, and the copy is what a later check compares against.
   */
  #contextSnapshot(): Readonly<Record<string, unknown>> {
    const context = this.#args.live.loadContext ?? {};
    return Object.freeze(
      Object.fromEntries(
        Reflect.ownKeys(context).map((key) => {
          const value: unknown = Reflect.get(context, key);
          return [
            key,
            Array.isArray(value) ? Object.freeze([...value]) : value,
          ];
        })
      )
    );
  }

  /** Resolves the loader outside render when a query's first request starts. */
  #resolveLoad(filter: string): NonNullable<SelectEngineInit["load"]> {
    const snapshot = this.#contextSnapshot();
    this.#requestLoadContext = snapshot;
    const load = this.#extensions.applyLoad(
      this.#args.load!,
      {
        loadContext: snapshot,
        filter,
        ...this.#extensionContext(),
        control: this.#control,
      },
      (entry) => this.#args.wrapEntry(entry)
    );
    return (query, opts) =>
      load(query, {
        ...opts,
        context: snapshot,
        config: this.config,
      });
  }

  /**
   * Warns once in development when both `options` and `load` are given; the source kind chosen at
   * construction wins. Checked on each load, since live `options` can fill in after construction.
   */
  #warnDualSource(): void {
    if (this.#dualSourceWarned || !this.#args.fixed.isAsync) {
      return;
    }
    // Runs inside the list's load, so its reads must not become reload inputs: resolving the
    // options reads the recipe's context and presentation arguments, and a change to any of them
    // would cancel the page in flight.
    const local = untrack(() =>
      typeof this.#args.live.options === "function"
        ? this.#args.live.options(this.config)
        : this.#args.live.options
    );
    if (local != null && (makeArray(local) as unknown[]).length > 0) {
      this.#dualSourceWarned = true;
      warn(
        "DSelect: `@options` and `@load` are mutually exclusive; `@load` takes precedence and `@options` is ignored.",
        false,
        { id: "discourse.d-select.dual-source" }
      );
    }
  }
}
