import { DEBUG } from "@glimmer/env";
import { assert } from "@ember/debug";
import type {
  SelectControl,
  SelectRecord,
} from "discourse/ui-kit/select/select-engine";
import type { SelectResolvedOption } from "./resolved-option.ts";

/** Where an option sits: pinned at the top while the list scrolls, or after every other option. */
export type SelectOptionPosition = "sticky" | "end";

/** Which side of the option a rule is drawn on. */
export type SelectOptionDivider = "before" | "after";

/** Bivariant in its record, so an option over a narrower record still fits a wider list. */
type SelectOptionAction<T> = {
  bivarianceHack(record: T, control: SelectControl): void;
}["bivarianceHack"];

/**
 * What an option does beyond standing for its record. Every setting is nullable, so a later
 * step can clear one with {@link SelectOption#with}.
 */
export interface SelectOptionSettings<T extends object = SelectRecord> {
  /** The option is listed but can't be picked. */
  disabled?: boolean | null;
  /** Secondary text drawn under the option's name and read as its description. */
  description?: string | null;
  /** The name shown for the option, in place of its record's; `""` shows none. */
  label?: string | null;
  /** The icon drawn beside the option, in place of its record's; `""` draws none. */
  icon?: string | null;
  /** Pins the option at the top, or holds it after every other option. */
  position?: SelectOptionPosition | null;
  /** Draws a rule between this option and its neighbour. */
  divider?: SelectOptionDivider | null;
  /**
   * Makes the option an action: picking it runs this with the record it was written for and the
   * select's control, and selects nothing.
   */
  onSelect?: SelectOptionAction<T> | null;
}

/**
 * What an option is: `"value"` for every caller's option, or one of the rows only the engine
 * builds, which no setting can produce.
 */
export type SelectOptionKind =
  | "value"
  | "none"
  | "create"
  | "text-header"
  | "text-footer"
  | "divider";

const SETTING_KEYS = new Set([
  "disabled",
  "description",
  "label",
  "icon",
  "position",
  "divider",
  "onSelect",
]);
const POSITIONS = new Set(["sticky", "end"]);
const DIVIDERS = new Set(["before", "after"]);
const NO_SETTINGS = Object.freeze({});

/** Callbacks already bound to their record, so carrying one never rebinds it. */
const BOUND_ACTIONS = new WeakSet<object>();

/**
 * The record each engine-built resolved option stands for. A resolved option handed back as an
 * entry means its record and nothing more, so its merged properties are never stored again as one
 * source's settings.
 */
const RESOLVED_RECORDS = new WeakMap<object, object>();

/** One entry the select lists: the record it stands for and the settings it was given. */
class Option<T extends object> {
  /**
   * Whether a value is an option. The check reads a private field, so a lookalike object never
   * passes.
   *
   * @param value - The value to check.
   */
  static is(value: unknown): value is Option<object> {
    return typeof value === "object" && value !== null && #record in value;
  }

  /**
   * The option's kind, which only the engine reads.
   *
   * @param option - The option.
   */
  static kindOf(option: Option<object>): SelectOptionKind {
    return option.#kind;
  }

  #record: T;
  #settings: Readonly<SelectOptionSettings<T>>;
  #kind: SelectOptionKind;

  /**
   * @param record - The record it stands for.
   * @param settings - Its settings, already merged and frozen.
   * @param kind - Whether it is a caller's option or a row only the engine builds.
   */
  constructor(
    record: T,
    settings: Readonly<SelectOptionSettings<T>>,
    kind: SelectOptionKind
  ) {
    this.#record = record;
    this.#settings = settings;
    this.#kind = kind;
    Object.freeze(this);
  }

  /** What was listed: the caller's own object, never a copy. */
  get record(): T {
    return this.#record;
  }

  /** The settings this option was given, for carrying them onto another record. */
  get settings(): Readonly<SelectOptionSettings<T>> {
    return this.#settings;
  }

  /** Whether the option is listed but can't be picked. */
  get disabled(): boolean {
    return !!this.#settings.disabled;
  }

  /** The text drawn under the option's name, if set. */
  get description(): string | undefined {
    return this.#settings.description ?? undefined;
  }

  /** The name shown in place of the record's, if set. `""` shows none. */
  get label(): string | undefined {
    return this.#settings.label ?? undefined;
  }

  /** The icon drawn in place of the record's, if set. `""` draws none. */
  get icon(): string | undefined {
    return this.#settings.icon ?? undefined;
  }

  /** Whether the option is pinned at the top or held after every other option, if set. */
  get position(): SelectOptionPosition | undefined {
    return this.#settings.position ?? undefined;
  }

  /** The side a rule is drawn on, if set. */
  get divider(): SelectOptionDivider | undefined {
    return this.#settings.divider ?? undefined;
  }

  /** Whether picking it runs its `onSelect` instead of selecting a value. */
  get action(): boolean {
    return typeof this.#settings.onSelect === "function";
  }

  /** Whether this is the option that creates a value from the query. */
  get create(): boolean {
    return this.#kind === "create";
  }

  /** Whether this is the single-select option that clears the value. */
  get none(): boolean {
    return this.#kind === "none";
  }

  /**
   * The same record with settings merged.
   *
   * @param settings - `undefined` keeps a setting and `null` clears it.
   * @returns A new option for the same record; this one is unchanged.
   */
  with(settings: SelectOptionSettings<T> = {}): Option<T> {
    return new Option(
      this.#record,
      mergeSettings(this.#settings, settings, this.#record),
      this.#kind
    );
  }
}

/** What the select lists. Made with {@link selectOption}. */
export type SelectOption<T extends object = SelectRecord> = Option<T>;

/**
 * What a list accepts: a record as it is, or a record wrapped with settings. Any object is a
 * record, so model classes and interfaces fit without an index signature.
 */
export type SelectOptionLike<T extends object = object> = T | SelectOption<T>;

function validateSettings(settings: object): void {
  if (!DEBUG) {
    return;
  }
  for (const key of Object.keys(settings)) {
    assert(
      key === "sticky"
        ? 'DSelect: an option has no `sticky` setting; use `position: "sticky"`.'
        : `DSelect: \`${key}\` is not an option setting. The settings are disabled, description, label, icon, position, divider and onSelect.`,
      SETTING_KEYS.has(key)
    );
  }
  const { position, divider, onSelect, label, icon, description } =
    settings as SelectOptionSettings;
  for (const [name, value] of [
    ["label", label],
    ["icon", icon],
    ["description", description],
  ] as const) {
    assert(
      `DSelect: an option's \`${name}\` is a string, not ${typeof value}.`,
      value == null || typeof value === "string"
    );
  }
  assert(
    `DSelect: an option's \`position\` is "sticky" or "end", not "${String(position)}".`,
    position == null || POSITIONS.has(position)
  );
  assert(
    `DSelect: an option's \`divider\` is "before" or "after", not "${String(divider)}".`,
    divider == null || DIVIDERS.has(divider)
  );
  assert(
    "DSelect: an option's `onSelect` must be a function.",
    onSelect == null || typeof onSelect === "function"
  );
}

function bindAction<T extends object>(
  action: SelectOptionAction<T>,
  record: T
): SelectOptionAction<T> {
  if (BOUND_ACTIONS.has(action)) {
    return action;
  }
  const bound = (_record: T, control: SelectControl) => action(record, control);
  BOUND_ACTIONS.add(bound);
  return bound;
}

function mergeSettings<T extends object>(
  current: Readonly<SelectOptionSettings<T>>,
  next: SelectOptionSettings<T>,
  record: T
): Readonly<SelectOptionSettings<T>> {
  validateSettings(next);
  const merged: Record<string, unknown> = { ...current };
  for (const [key, value] of Object.entries(next)) {
    if (value === undefined) {
      continue;
    }
    if (value === null) {
      delete merged[key];
      continue;
    }
    // Bound once, to the record it was written for, so a recipe carrying a caller's action onto
    // its own record still hands the caller's record back.
    merged[key] =
      key === "onSelect"
        ? bindAction(value as SelectOptionAction<T>, record)
        : value;
  }
  return Object.freeze(merged) as Readonly<SelectOptionSettings<T>>;
}

function build<T extends object>(
  record: T,
  settings: SelectOptionSettings<T> | undefined,
  kind: SelectOptionKind
): Option<T> {
  return new Option(
    record,
    settings ? mergeSettings(NO_SETTINGS, settings, record) : NO_SETTINGS,
    kind
  );
}

/**
 * Lists a record with settings. A wrapped record is still an option, the way `<option disabled>`
 * is still an option, and everything the select hands back is the record.
 *
 * @param entry - The record, or an option to give more settings.
 * @param settings - What the option does; `undefined` keeps a setting and `null` clears it.
 * @returns The option.
 */
export function selectOption(
  entry: SelectResolvedOption,
  settings?: SelectOptionSettings<SelectRecord>
): SelectOption<SelectRecord>;
/**
 * Lists a record with settings, or gives an option more settings.
 *
 * @param entry - The record, or an option to give more settings.
 * @param settings - What the option does; `undefined` keeps a setting and `null` clears it.
 * @returns The option.
 */
export function selectOption<T extends object>(
  entry: SelectOptionLike<T>,
  settings?: SelectOptionSettings<T>
): SelectOption<T>;
export function selectOption<T extends object>(
  entry: SelectOptionLike<T>,
  settings?: SelectOptionSettings<T>
): SelectOption<T> {
  if (Option.is(entry)) {
    return (entry as Option<T>).with(settings);
  }
  if (RESOLVED_RECORDS.has(entry as object)) {
    return build(recordOf(entry), settings, "value");
  }
  assert(
    `DSelect: an option stands for an object record, not ${entry === null ? "null" : typeof entry}.`,
    typeof entry === "object" && entry !== null
  );
  return build(entry as T, settings, "value");
}

/** Whether a list entry is an option rather than a bare record. */
export function isSelectOption(value: unknown): value is SelectOption<object> {
  return Option.is(value);
}

/**
 * The record behind a list entry, wrapped or not. A resolved option stands for its record.
 *
 * @param entry - A resolved option.
 * @returns The record.
 */
export function recordOf(entry: SelectResolvedOption): SelectRecord;
/**
 * The record behind a list entry, wrapped or not.
 *
 * @param entry - A record or an option.
 * @returns The record.
 */
export function recordOf<T extends object>(entry: SelectOptionLike<T>): T;
export function recordOf<T extends object>(entry: SelectOptionLike<T>): T {
  if (Option.is(entry)) {
    return (entry as Option<T>).record;
  }
  return (
    (RESOLVED_RECORDS.get(entry as object) as T | undefined) ?? (entry as T)
  );
}

/**
 * Marks an engine-built resolved option as standing for its record. Internal to the select engine.
 *
 * @param option - The resolved option.
 * @param record - The record it stands for.
 */
export function registerResolvedRecord(option: object, record: object): void {
  RESOLVED_RECORDS.set(option, record);
}

/**
 * The record behind an entry the engine holds. The engine reads records through their fields,
 * so it treats every object a caller listed as one. Internal to the select engine.
 */
export function entryRecord(entry: SelectOptionLike): SelectRecord {
  return recordOf(entry) as SelectRecord;
}

/** Which of the engine's own options this is; `"value"` for every caller's option. */
export function optionKind(option: SelectOption<object>): SelectOptionKind {
  return Option.kindOf(option);
}

/** Builds one of the engine's own options. Internal to the select engine. */
export function engineOption<T extends object>(
  kind: SelectOptionKind,
  record: T,
  settings?: SelectOptionSettings<T>
): SelectOption<T> {
  return build(record, settings, kind);
}

/** Whether two settings objects hold the same values. */
export function sameSettings(
  a: Readonly<SelectOptionSettings<object>>,
  b: Readonly<SelectOptionSettings<object>>
): boolean {
  if (a === b) {
    return true;
  }
  const keys = Object.keys(a) as (keyof SelectOptionSettings)[];
  return (
    keys.length === Object.keys(b).length &&
    keys.every((key) => Object.hasOwn(b, key) && Object.is(a[key], b[key]))
  );
}
