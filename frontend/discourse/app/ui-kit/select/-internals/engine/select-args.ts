import { DEBUG } from "@glimmer/env";
import { createCache, getValue } from "@glimmer/tracking/primitives/cache";
import { assert, warn } from "@ember/debug";
import { makeArray } from "discourse/lib/helpers";
import type { SelectConfig } from "discourse/ui-kit/select/-internals/engine/customizations";
import {
  entryRecord,
  isSelectOption,
  type SelectOption,
  selectOption,
  type SelectOptionLike,
} from "discourse/ui-kit/select/-internals/engine/select-option";
import { renderSelectText } from "discourse/ui-kit/select/-internals/engine/select-texts";
import type {
  SelectEngineHooks,
  SelectEngineInit,
  SelectId,
  SelectRecord,
  SelectValue,
  SelectValueRecordsBuilder,
} from "discourse/ui-kit/select/select-engine";

/** The default `kindContext` and `instanceContext` data when none was provided. */
const EMPTY_CONTEXT: object = Object.freeze({});

/** The arguments read once, at construction. A later change to one of them has no effect. */
const FIXED_KEYS = [
  "kind",
  "identifier",
  "load",
  "normalizeKey",
  "iconField",
  "descriptionField",
  "filterBy",
  "resolveValue",
  "resolveValues",
  "createOption",
  "createUnresolvedRecord",
  "extraOptions",
  "groupBy",
  "groupHeader",
  "groupFooter",
] as const;

/** The call site's arguments without the host's callbacks, which the engine reads from `hooks`. */
export type SelectLiveArgs = Omit<
  SelectEngineInit,
  Exclude<keyof SelectEngineHooks, "multiple">
>;

/** The read-once arguments, with their defaults applied. */
export type SelectFixedArgs = Pick<
  SelectEngineInit,
  (typeof FIXED_KEYS)[number]
> & {
  valueField: string;
  labelField: string;
  groupDividers: boolean;
  /** The select-kit names the select answers to, from `legacyKind`. */
  legacyKinds: readonly string[];
  /** Whether the select pages a server source rather than filtering a client list. */
  isAsync: boolean;
  /**
   * Whether the call site declared `valueRecords` at all, as opposed to it merely being empty
   * right now. An empty but declared argument is the late-arrival pattern mid-flight, and the
   * misconfiguration assert must not fire on it.
   */
  valueRecordsDeclared: boolean;
};

/**
 * The engine's view of its inputs. `live` is the call site's argument object, read on every
 * access so a changed `@arg` reaches every reader; `fixed` holds what is read once; `hooks` are
 * the host's own callbacks. Getters remain only where a read defaults, normalizes or asserts.
 * Also hosts the pure field-driven helpers (`valueKey`, `recordValue`, `recordLabel`,
 * `dedupeValues`) so every collaborator applies `valueField`/`labelField` identically.
 */
export default class SelectArgsView {
  readonly live: Readonly<SelectLiveArgs>;
  readonly hooks: SelectEngineHooks;
  readonly fixed: Readonly<SelectFixedArgs>;
  #hasWarnedMaximum = false;

  /** Attached after customization setup and before source validation. */
  #readResolvedOptions?: () => SelectConfig;

  /** Each list the caller passed with the entries it was wrapped from, so it is wrapped again only when they change. */
  #wrapped = new WeakMap<
    readonly unknown[],
    { entries: readonly unknown[]; options: readonly SelectOption[] }
  >();

  /** Records that looked like options which were never wrapped, warned about once per engine. */
  #warnedUnwrapped = false;
  #builtValueRecords = new WeakMap<
    SelectValueRecordsBuilder,
    WeakMap<
      object,
      ReturnType<typeof createCache<SelectRecord | SelectRecord[]>>
    >
  >();

  /** Each `valueRecords` list with the entries it was indexed from, as for the wrapped lists. */
  #valueRecordIndexes = new WeakMap<
    readonly unknown[],
    {
      entries: readonly unknown[];
      present: readonly SelectOptionLike[];
      index: ReadonlyMap<string, SelectOptionLike>;
    }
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
  constructor(live: SelectEngineInit = {}, hooks?: SelectEngineHooks) {
    // BRIDGE(5.1): the old single-argument form, until the tests pass hooks.
    if (!hooks) {
      [live, hooks] = isLegacyInit(live) ? bridgeLegacyInit(live) : [live, {}];
    }
    this.live = live as SelectLiveArgs;
    this.hooks = hooks;
    const fixed: Record<string, unknown> = {};
    for (const key of FIXED_KEYS) {
      fixed[key] = live[key];
    }
    const valueField = live.valueField ?? "id";
    // Values are unique by contract (selection identity, row keys), so grouping by the value
    // field deterministically yields one group per row. This certain misuse fails loudly; a
    // function `groupBy` can express the same mapping, but its outcome has no static tell.
    assert(
      `DSelect: \`@groupBy\` ("${String(live.groupBy)}") is the value field, so every row ` +
        `would become its own group. Group by a coarser key.`,
      typeof live.groupBy !== "string" || live.groupBy !== valueField
    );
    this.fixed = Object.freeze({
      ...(fixed as Pick<SelectEngineInit, (typeof FIXED_KEYS)[number]>),
      valueField,
      labelField: live.labelField ?? "name",
      groupDividers: live.groupDividers ?? true,
      legacyKinds: Object.freeze(makeArray(live.legacyKind as string[])),
      isAsync: typeof live.load === "function",
      valueRecordsDeclared: "valueRecords" in live,
    });
  }

  /** Whether composed options omit the held selection. */
  get hideSelected(): boolean {
    return this.live.hideSelected ?? false;
  }

  get multiple(): boolean {
    return this.hooks.multiple?.() ?? this.live.multiple ?? false;
  }

  get locked(): boolean {
    return this.hooks.locked?.() ?? false;
  }

  get minChars(): number {
    const minChars = this.live.minChars;
    assert(
      `DSelect: \`@minChars\` (${minChars}) must be 2 or more. Any query of one character ` +
        `already searches, so leave it out for no minimum.`,
      minChars == null || minChars >= 2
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

  /** Multi-only; false, numbers below one, and NaN normalize to no cap. */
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

  get minimum(): number {
    if (!this.multiple) {
      return 0;
    }
    const raw = this.live.minimum;
    return raw != null && raw >= 1 ? Math.floor(raw) : 0;
  }

  get valueRecords(): SelectRecord | SelectRecord[] | undefined {
    const source = this.live.valueRecords;
    if (typeof source !== "function") {
      return source;
    }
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

  get kindContext(): object {
    return this.live.kindContext ?? EMPTY_CONTEXT;
  }

  get instanceContext(): object {
    return this.live.instanceContext ?? EMPTY_CONTEXT;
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
      ["label", this.fixed.labelField],
      ["description", this.fixed.descriptionField],
      ["icon", this.fixed.iconField],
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
    const source = this.valueRecords as
      | SelectOptionLike
      | readonly SelectOptionLike[]
      | null
      | undefined;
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
    let cached = this.#valueRecordIndexes.get(list);
    // Reading every entry also consumes a tracked list's contents, and catches an edit in place.
    if (!cached || !sameEntries(cached.entries, list)) {
      const present = list.filter((entry) => entry != null);
      cached = {
        entries: [...list],
        present,
        index: indexByKey(present, keyOf),
      };
      this.#valueRecordIndexes.set(list, cached);
    }
    return lookUpByKey(cached.index, cached.present, key, keyOf);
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
    return lookUpByKey(index, options, key, keyOf);
  }

  /** Connects engine-owned resolution without making raw option reads depend on it. */
  attachResolvedOptions(read: () => SelectConfig): void {
    this.#readResolvedOptions = read;
  }

  /**
   * Two ids denote the same option iff their string forms match after `normalizeKey`, so a
   * bound "5" selects record id 5 (and vice-versa). Nullish never matches an id.
   */
  valueKey(value: SelectId): string | null {
    if (value == null) {
      return null;
    }
    const key = String(value);
    const normalize = this.fixed.normalizeKey;
    return normalize ? normalize(key) : key;
  }

  /** Removes duplicate normalized ids while preserving first-occurrence order. */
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

  recordValue(record: SelectRecord | null | undefined): SelectId {
    return record?.[this.fixed.valueField];
  }

  recordLabel(record: SelectRecord | null | undefined): unknown {
    return record?.[this.fixed.labelField];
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
    this.#warnUnwrapped(entry);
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
      `DSelect: an option needs its \`${this.fixed.valueField}\` or \`${this.fixed.labelField}\` field. ` +
        "An option spread into an object loses its record; pass the option, or `option.record`.",
      record[this.fixed.valueField] !== undefined ||
        record[this.fixed.labelField] !== undefined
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
    if (!DEBUG || this.#warnedUnwrapped) {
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
export function indexByKey<T>(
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
 * Looks a key up through an index, which only accelerates the lookup: a hit is re-checked and a
 * miss walks the list, so a record whose key changed in place still answers for its new key,
 * and a tracked key is consumed by the read. A record changed in place to a key a later record
 * already holds does not displace it: duplicates are settled when the list is indexed.
 *
 * @param index - The list's index, from {@link indexByKey}.
 * @param items - The list the index was built from.
 * @param key - The normalized key to find.
 * @param keyOf - The item's normalized key, or `null` when it has none.
 */
export function lookUpByKey<T>(
  index: ReadonlyMap<string, T>,
  items: readonly T[],
  key: string,
  keyOf: (item: T) => string | null
): T | undefined {
  const hit = index.get(key);
  if (hit !== undefined && keyOf(hit) === key) {
    return hit;
  }
  return items.find((item) => item != null && keyOf(item) === key);
}

/** BRIDGE(5.1): the presentation arguments the old form passed through `getArgs`. */
const LEGACY_PRESENTATION_KEYS = new Set([
  "caretIcon",
  "iconOnly",
  "searchIcon",
  "icon",
  "showCaret",
  "clearMode",
  "ariaRequired",
  "loadingStatus",
  "disabled",
  "ariaLabelledBy",
  "selectedIcon",
]);

/** BRIDGE(5.1): the old keys whose thunk, when given, replaces the key outright. */
const LEGACY_REPLACING_READERS = new Set([
  "kindConfig",
  "kindTexts",
  "kindTextWrappers",
  "loadContext",
]);

/** BRIDGE(5.1): whether an argument object uses the old form, with thunks or host callbacks. */
function isLegacyInit(init: SelectEngineInit): boolean {
  return Object.keys(init).some(
    (key) =>
      /^get[A-Z]/.test(key) ||
      key === "legacyKinds" ||
      [
        "onChange",
        "onReloadList",
        "onReconfirm",
        "onBulkUnchanged",
        "onUpdateStart",
        "requestClose",
        "legacy",
      ].includes(key)
  );
}

/**
 * BRIDGE(5.1): reads the old single-argument form, whose live inputs were `get*` thunks and
 * whose host callbacks sat beside them, as live arguments and hooks.
 */
function bridgeLegacyInit(
  init: SelectEngineInit
): [SelectEngineInit, SelectEngineHooks] {
  const old = init as Record<string, unknown>;
  const reader = (key: string) =>
    old[`get${key[0].toUpperCase()}${key.slice(1)}`] as
      | (() => unknown)
      | undefined;
  const presentation = () =>
    (old.getArgs as (() => Record<string, unknown>) | undefined)?.();
  const live = new Proxy(old, {
    get(target, key) {
      if (typeof key !== "string") {
        return Reflect.get(target, key);
      }
      if (LEGACY_PRESENTATION_KEYS.has(key)) {
        return presentation()?.[key];
      }
      if (LEGACY_REPLACING_READERS.has(key)) {
        const read = reader(key);
        return read ? read() : target[key];
      }
      switch (key) {
        case "value":
          return reader("value")?.() ?? null;
        case "noneOption":
          return presentation()?.noneOption ?? target.noneOption;
        case "texts":
          return reader("texts")?.();
        case "legacyKind":
          return target.legacyKinds;
      }
      return reader(key)?.() ?? target[key];
    },
    has(target, key) {
      if (key === "valueRecords") {
        return target.getValueRecords != null || target.valueRecords != null;
      }
      return Reflect.has(target, key);
    },
  }) as SelectEngineInit;
  const hooks: SelectEngineHooks = {
    multiple: old.getMultiple as SelectEngineHooks["multiple"],
    locked: old.getLocked as SelectEngineHooks["locked"],
    onChange: old.onChange as SelectEngineHooks["onChange"],
    onReloadList: old.onReloadList as SelectEngineHooks["onReloadList"],
    onReconfirm: old.onReconfirm as SelectEngineHooks["onReconfirm"],
    onBulkUnchanged:
      old.onBulkUnchanged as SelectEngineHooks["onBulkUnchanged"],
    onUpdateStart: old.onUpdateStart as SelectEngineHooks["onUpdateStart"],
    requestClose: old.requestClose as SelectEngineHooks["requestClose"],
    legacy: old.legacy as SelectEngineHooks["legacy"],
  };
  return [live, hooks];
}

/** Legacy select-kit takes a settings hash as `@options`; here it is the list. */
function assertOptionsList(options: unknown): void {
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

export { assertOptionsList };
