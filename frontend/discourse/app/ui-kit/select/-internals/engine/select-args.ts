import { DEBUG } from "@glimmer/env";
import { createCache, getValue } from "@glimmer/tracking/primitives/cache";
import { assert, warn } from "@ember/debug";
import type {
  SelectEngineHooks,
  SelectEngineInit,
  SelectId,
  SelectRecord,
  SelectValue,
  SelectValueRecordsBuilder,
} from "discourse/ui-kit/select/select-engine";
import {
  entryRecord,
  isSelectOption,
  type SelectOption,
  selectOption,
  type SelectOptionLike,
} from "./select-option.ts";
import { recipeTextKeys, renderSelectText } from "./select-texts.ts";
import type { SelectConfig } from "./types.ts";

/** The default `kindContext` and `instanceContext` data when none was provided. */
const EMPTY_CONTEXT: object = Object.freeze({});

/** The arguments the engine is built around, with their defaults applied. */
export type SelectFixedArgs = Pick<
  SelectEngineInit,
  "kind" | "identifier" | "load" | "normalizeKey"
> & {
  /** The field holding a record's value: `@valueField`, or `"id"`. */
  valueField: string;
  /** Whether the select pages a server source rather than filtering a client list. */
  isAsync: boolean;
  /**
   * Whether the call site declared `valueRecords` at all, as opposed to it merely being empty
   * right now. An empty but declared argument is the late-arrival pattern mid-flight, and the
   * misconfiguration assert must not fire on it.
   */
  valueRecordsDeclared: boolean;
};

/** An object's keys as one comparable text, whatever their order. */
function sortedKeys(object: object | undefined): string {
  return Object.keys(object ?? {})
    .sort()
    .join();
}

/**
 * What can't change once the engine is built: its extensions, its source and the keys of
 * everything it has seen depend on these. Each is named as the failure names it.
 *
 * @param live - The call site's arguments.
 */
function builtAround(live: SelectEngineInit): Record<string, unknown> {
  return {
    "`@kind`": live.kind,
    "`@identifier`": live.identifier,
    "`@valueField`": live.valueField ?? "id",
    "`@normalizeKey`": live.normalizeKey,
    "Whether `@load` is given": typeof live.load === "function",
    "The keys of `@kindConfig`": sortedKeys(live.kindConfig),
    "The recipe's own keys in `@kindTexts`": recipeTextKeys(live.kindTexts)
      .sort()
      .join(),
    "The keys of `@kindTextWrappers`": sortedKeys(live.kindTextWrappers),
  };
}

/**
 * The engine's view of its inputs. Getters exist only where a read defaults, normalizes or
 * asserts. It also holds the helpers that read `valueField` and `labelField` (`valueKey`,
 * `recordValue`, `recordLabel`, `dedupeValues`), so every part of the engine reads them the
 * same way.
 */
export default class SelectArgsView {
  /** The call site's arguments, read on every access so a changed `@arg` reaches every reader. */
  readonly live: Readonly<SelectEngineInit>;

  /** The host's callbacks. */
  readonly hooks: SelectEngineHooks;

  /** The arguments the engine is built around, as they were at construction. */
  readonly fixed: Readonly<SelectFixedArgs>;

  /** What {@link assertFixed} compares with. Unset in production. */
  #builtAround?: Record<string, unknown>;
  #hasWarnedMaximum = false;

  /** Attached after extension setup and before source validation. */
  #readResolvedOptions?: () => SelectConfig;

  /**
   * Each list the caller passed with the entries it was wrapped from, so it is wrapped again only
   * when they change.
   */
  #wrapped = new WeakMap<
    readonly unknown[],
    { entries: readonly unknown[]; options: readonly SelectOption[] }
  >();

  /** Records that looked like options which were never wrapped, warned about once per engine. */
  #warnedUnwrapped = false;

  /** Each `valueRecords` builder's result, cached per config snapshot. */
  #builtValueRecords = new WeakMap<
    SelectValueRecordsBuilder,
    WeakMap<
      object,
      ReturnType<typeof createCache<SelectOptionLike | SelectOptionLike[]>>
    >
  >();

  /**
   * Each `valueRecords` list's key index, rebuilt when a tracked list or record it read changes.
   * A plain list or record changed in place is not seen, so callers pass new ones instead.
   */
  #valueRecordIndexes = new WeakMap<
    readonly unknown[],
    ReturnType<typeof createCache<ReadonlyMap<string, SelectOptionLike>>>
  >();

  /** Each wrapped option list with its key index. A wrapped list is frozen and never edited. */
  #optionIndexes = new WeakMap<
    readonly SelectOption[],
    ReadonlyMap<string, SelectOption>
  >();

  /**
   * @param live - The call site's arguments, read live.
   * @param hooks - The host's callbacks.
   */
  constructor(live: SelectEngineInit = {}, hooks: SelectEngineHooks = {}) {
    this.live = live;
    this.hooks = hooks;
    if (DEBUG) {
      this.#builtAround = builtAround(live);
    }
    assert(
      "DSelect: `@debounce` waits for a server source. A client `@options` list filters at once.",
      !live.debounce || typeof live.load === "function"
    );
    this.fixed = Object.freeze({
      kind: live.kind,
      identifier: live.identifier,
      load: live.load,
      normalizeKey: live.normalizeKey,
      valueField: live.valueField ?? "id",
      isAsync: typeof live.load === "function",
      valueRecordsDeclared: "valueRecords" in live,
    });
  }

  /** The field holding a record's label: `@labelField`, or `"name"`. */
  get labelField(): string {
    return this.live.labelField ?? "name";
  }

  /** Whether a group without a header gets a divider before it: `@groupDividers`, or true. */
  get groupDividers(): boolean {
    return this.live.groupDividers ?? true;
  }

  /** The server source's loader. One taken away asserts, and production keeps the first. */
  get load(): SelectEngineInit["load"] {
    return this.live.load ?? this.fixed.load;
  }

  /** Whether held options are left out of the list: `@hideSelected`, or false. */
  get hideSelected(): boolean {
    return this.live.hideSelected ?? false;
  }

  /** Whether the select holds several values; a host override wins over `@multiple`. */
  get multiple(): boolean {
    return this.hooks.multiple?.() ?? this.live.multiple ?? false;
  }

  /** Whether selection writes are locked, as the host decides. False when it doesn't say. */
  get locked(): boolean {
    return this.hooks.locked?.() ?? false;
  }

  /** The query length a search needs: `0` when omitted. Asserts below 2 or on a fraction. */
  get minChars(): number {
    const minChars = this.live.minChars;
    assert(
      `DSelect: \`@minChars\` (${minChars}) must be a whole number of 2 or more. Any query of ` +
        `one character already searches, so leave it out for no minimum.`,
      minChars == null || (Number.isInteger(minChars) && minChars >= 2)
    );
    return minChars ?? 0;
  }

  /** The single-select none option's label, or `null` while it is off or the select is multiple. */
  get noneLabel(): string | null {
    const config = this.#readResolvedOptions?.();
    if (this.multiple || !config?.noneOption) {
      return null;
    }
    return renderSelectText(config, "noneLabel");
  }

  /** The engine's immutable core and recipe snapshot, for downstream consumers only. */
  get config(): SelectConfig {
    return this.#readResolvedOptions!();
  }

  /**
   * The most values a multi-select can hold, or `null` for no cap. `false`, numbers below one
   * and `NaN` mean no cap. A single select has none.
   */
  get maximum(): number | null {
    const raw = this.live.maximum;
    if (
      DEBUG &&
      !this.#hasWarnedMaximum &&
      typeof raw === "number" &&
      !(raw >= 1)
    ) {
      this.#hasWarnedMaximum = true;
      warn(
        "DSelect: @maximum below 1 or NaN means no cap. Use @maximum={{false}} for no cap.",
        false,
        { id: "discourse.d-select.maximum-below-one" }
      );
    }
    if (!this.multiple) {
      return null;
    }
    return typeof raw === "number" && raw >= 1 ? Math.floor(raw) : null;
  }

  /** A multi-select's advisory minimum, rounded down. 0 below one and for a single select. */
  get minimum(): number {
    if (!this.multiple) {
      return 0;
    }
    const raw = this.live.minimum;
    return raw != null && raw >= 1 ? Math.floor(raw) : 0;
  }

  /**
   * The `@valueRecords` argument. A builder is called with the resolved config, and its result
   * is reused until the config or what the builder reads changes.
   */
  get valueRecords(): SelectOptionLike | SelectOptionLike[] | undefined {
    const live = this.live.valueRecords;
    if (typeof live !== "function") {
      return live;
    }
    // A record is never a function, so a function here is the builder.
    const source = live as SelectValueRecordsBuilder;
    // Built once per builder and config snapshot. The cache keeps tracking what the builder
    // reads, so a change there rebuilds it even while the snapshot stays the same.
    const options = this.#readResolvedOptions!();
    let bySnapshot = this.#builtValueRecords.get(source);
    if (!bySnapshot) {
      bySnapshot = new WeakMap();
      this.#builtValueRecords.set(source, bySnapshot);
    }
    let cache = bySnapshot.get(options);
    if (!cache) {
      cache = createCache(() => source(options));
      bySnapshot.set(options, cache);
    }
    return getValue(cache);
  }

  /** The `@kindContext` data passed to extensions, or an empty object. */
  get kindContext(): object {
    return this.live.kindContext ?? EMPTY_CONTEXT;
  }

  /** The `@instanceContext` data passed to extensions, or an empty object. */
  get instanceContext(): object {
    return this.live.instanceContext ?? EMPTY_CONTEXT;
  }

  /**
   * Fails when an argument the engine is built around has changed. It reads each one live, so a
   * render that calls it runs it again after a change. Only for development builds, tests
   * included: production keeps what the engine was built with.
   */
  assertFixed(): void {
    for (const [name, value] of Object.entries(builtAround(this.live))) {
      assert(
        `DSelect: ${name} can't change once the select is created. Render a new select instead.`,
        value === this.#builtAround![name]
      );
    }
  }

  /**
   * The label, description and icon a copy of a record shows differently from it, through the
   * configured fields, as explicit properties. A field the copy cleared or made non-text means
   * none, except the label, which always reads as text.
   *
   * @param original - The record the copy stands for.
   * @param copy - The copy.
   */
  changedPresentation(
    original: SelectRecord,
    copy: SelectRecord
  ): { label?: string; description?: string; icon?: string } | undefined {
    const changed: { label?: string; description?: string; icon?: string } = {};
    const fields = [
      ["label", this.labelField],
      ["description", this.live.descriptionField],
      ["icon", this.live.iconField],
    ] as const;
    for (const [name, field] of fields) {
      if (!field || copy[field] === original[field]) {
        continue;
      }
      const value = copy[field];
      if (name === "label") {
        changed.label = String(value ?? "");
      } else {
        changed[name] = typeof value === "string" ? value : "";
      }
    }
    return Object.keys(changed).length ? changed : undefined;
  }

  /**
   * The `valueRecords` record for a value key, the first one listed winning.
   *
   * @param key - A normalized key, as {@link valueKey} returns.
   */
  valueRecordFor(key: string): SelectRecord | undefined {
    const entry = this.valueRecordEntryFor(key);
    return entry === undefined ? undefined : entryRecord(entry);
  }

  /**
   * The `valueRecords` entry for a value key, as given: an option keeps its settings.
   *
   * @param key - A normalized key, as {@link valueKey} returns.
   */
  valueRecordEntryFor(key: string): SelectOptionLike | undefined {
    const source = this.valueRecords;
    if (source == null) {
      return undefined;
    }
    const keyOf = (entry: SelectOptionLike) =>
      this.#keyOfRecord(entryRecord(entry));
    if (!Array.isArray(source)) {
      return keyOf(source as SelectOptionLike) === key
        ? (source as SelectOptionLike)
        : undefined;
    }
    const list = source as readonly SelectOptionLike[];
    let index = this.#valueRecordIndexes.get(list);
    if (!index) {
      index = createCache(() =>
        indexByKey(
          list.filter((entry) => entry != null),
          keyOf
        )
      );
      this.#valueRecordIndexes.set(list, index);
    }
    return getValue(index)!.get(key);
  }

  /**
   * A wrapped list's option for a value key, the first one listed winning.
   *
   * @param options - A list {@link wrapEntries} returned.
   * @param key - A normalized key, as {@link valueKey} returns.
   */
  findOption(
    options: readonly SelectOption[],
    key: string
  ): SelectOption | undefined {
    const keyOf = (option: SelectOption) => this.#keyOfRecord(option.record);
    let index = this.#optionIndexes.get(options);
    if (!index) {
      index = indexByKey(options, keyOf);
      this.#optionIndexes.set(options, index);
    }
    return index.get(key);
  }

  /**
   * Gives the view its config reader. Call it once, before `config`, `noneLabel` or a
   * `valueRecords` builder is read.
   *
   * @param read - Returns the current resolved config.
   */
  attachResolvedOptions(read: () => SelectConfig): void {
    this.#readResolvedOptions = read;
  }

  /**
   * The key that identifies a value: its string form, passed through `@normalizeKey` when given.
   * Two ids name the same option when their keys match, so a bound `"5"` selects the record
   * with id `5`.
   *
   * @param value - The id.
   * @returns The key, or `null` for a nullish id, which matches no option.
   */
  valueKey(value: SelectId): string | null {
    if (value == null) {
      return null;
    }
    const key = String(value);
    const normalize = this.fixed.normalizeKey;
    return normalize ? normalize(key) : key;
  }

  /**
   * Removes the ids whose key repeats an earlier one, keeping the order.
   *
   * @param values - The ids.
   */
  dedupeValues(values: SelectId[]): SelectId[] {
    const seen = new Set<string | null>();
    return values.filter((value) => {
      const key = this.valueKey(value);
      if (seen.has(key)) {
        return false;
      }
      seen.add(key);
      return true;
    });
  }

  /**
   * Reads a value in single mode. Turning `@multiple` off can leave the parent holding an array,
   * which is read without rewriting the parent's value: empty is no value and one id carries
   * over. More than one is a consumer mistake, so it asserts; production keeps the first.
   *
   * @param raw - The bound value.
   * @returns The single held id, or `null`.
   */
  singleValue(raw: SelectValue | undefined): SelectId | null {
    if (!Array.isArray(raw)) {
      return raw ?? null;
    }
    assert(
      `DSelect: a single-select is holding ${raw.length} values. Pass a single value (or ` +
        `none) to \`@value\` when turning \`@multiple\` off.`,
      raw.length <= 1
    );
    return raw[0] ?? null;
  }

  /**
   * A record's value, read through `valueField`.
   *
   * @param record - The record, if any.
   */
  recordValue(record: SelectRecord | null | undefined): SelectId {
    return record?.[this.fixed.valueField];
  }

  /**
   * A record's label as stored, read through `labelField`. Callers turn it into text.
   *
   * @param record - The record, if any.
   */
  recordLabel(record: SelectRecord | null | undefined): unknown {
    return record?.[this.labelField];
  }

  /**
   * One entry as an option: an option as it is, a record wrapped with no settings.
   *
   * @param entry - What a list, a builder or a loader returned.
   */
  wrapEntry(entry: SelectOptionLike): SelectOption {
    if (isSelectOption(entry)) {
      return entry as SelectOption;
    }
    if (DEBUG) {
      this.#warnUnwrapped(entry);
    }
    return selectOption(entry as SelectRecord);
  }

  /**
   * A list as options, one per value: a repeated non-null value keeps the first option. A list
   * the caller passed is wrapped once and the result reused while it holds the same entries,
   * so a list changed in place is wrapped again.
   *
   * @param entries - The records and options to wrap.
   */
  wrapEntries(
    entries: readonly SelectOptionLike[] | null | undefined
  ): readonly SelectOption[] {
    if (entries == null) {
      return [];
    }
    const cached = this.#wrapped.get(entries);
    // Reading every entry also consumes a tracked list's contents, so an edit re-renders.
    if (cached && sameEntries(cached.entries, entries)) {
      return cached.options;
    }
    const options = this.#wrapList(entries);
    this.#wrapped.set(entries, { entries: [...entries], options });
    return options;
  }

  /**
   * A loaded page as options, without removing repeated values: the paged source does that
   * across every page it holds, so keying the page here too would read each value twice.
   *
   * @param entries - The records and options one page returned.
   */
  wrapPage(entries: readonly SelectOptionLike[]): readonly SelectOption[] {
    const records = DEBUG ? new Set<object>() : undefined;
    return Object.freeze(
      entries.map((entry) => {
        const option = this.wrapEntry(entry);
        if (DEBUG) {
          this.#assertEntry(option, records!);
        }
        return option;
      })
    );
  }

  #keyOfRecord(record: SelectRecord): string | null {
    return this.valueKey(this.recordValue(record));
  }

  #wrapList(entries: readonly SelectOptionLike[]): readonly SelectOption[] {
    const keys = new Set<string>();
    const records = DEBUG ? new Set<object>() : undefined;
    const options: SelectOption[] = [];
    for (const entry of entries) {
      const option = this.wrapEntry(entry);
      if (DEBUG) {
        this.#assertEntry(option, records!);
      }
      const key = this.valueKey(this.recordValue(option.record));
      if (key != null) {
        if (keys.has(key)) {
          continue;
        }
        keys.add(key);
      }
      options.push(option);
    }
    return Object.freeze(options);
  }

  /** Development checks for a caller's entry, where the value and label fields are known. */
  #assertEntry(option: SelectOption, records: Set<object>): void {
    const record = option.record;
    assert(
      `DSelect: an option needs its \`${this.fixed.valueField}\` or \`${this.labelField}\` field. ` +
        "An option spread into an object loses its record; pass the option, or `option.record`.",
      record[this.fixed.valueField] !== undefined ||
        record[this.labelField] !== undefined
    );
    if (records.has(record)) {
      assert(
        `DSelect: the same record is listed twice ("${String(this.recordLabel(record) ?? this.recordValue(record))}"). ` +
          "Give one record one option.",
        false
      );
    }
    records.add(record);
  }

  /** A bare record shaped like an option almost always means one that should have been wrapped. */
  #warnUnwrapped(entry: SelectOptionLike): void {
    if (this.#warnedUnwrapped) {
      return;
    }
    const record = entry as SelectRecord;
    if (typeof record?.onSelect === "function" || record?.sticky != null) {
      this.#warnedUnwrapped = true;
      warn(
        "DSelect: a record carries `onSelect` or `sticky`, which are plain data on a record. " +
          'Wrap it to give it settings: `selectOption(record, { onSelect })` or `{ position: "sticky" }`.',
        false,
        { id: "discourse.d-select.unwrapped-option" }
      );
    }
  }
}

/**
 * Whether a list still holds exactly the entries it was cached from, compared by identity. An
 * indexed loop, because `every` skips holes and would miss a deleted slot.
 */
function sameEntries(
  cached: readonly unknown[],
  entries: readonly unknown[]
): boolean {
  if (cached.length !== entries.length) {
    return false;
  }
  for (let index = 0; index < entries.length; index++) {
    if (!(index in entries) || !Object.is(entries[index], cached[index])) {
      return false;
    }
  }
  return true;
}

/**
 * Indexes a list by value key, the first item for a key winning.
 *
 * @param items - The list to index.
 * @param keyOf - The item's normalized key, or `null` when it has none.
 */
function indexByKey<T>(
  items: readonly T[],
  keyOf: (item: T) => string | null
): Map<string, T> {
  const index = new Map<string, T>();
  for (const item of items) {
    const key = keyOf(item);
    if (key != null && !index.has(key)) {
      index.set(key, item);
    }
  }
  return index;
}

/**
 * Asserts in development that `@options` is a list, or a function returning one.
 *
 * @param options - The `@options` argument.
 */
export function assertOptionsList(options: unknown): void {
  if (
    options == null ||
    Array.isArray(options) ||
    typeof options === "function"
  ) {
    return;
  }
  assert(
    "DSelect: `@options` is the list of options (an array, or a function returning one), " +
      `not ${Object.prototype.toString.call(options)}; settings are named arguments.`,
    false
  );
}
