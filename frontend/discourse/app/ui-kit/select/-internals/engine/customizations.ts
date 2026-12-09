import { DEBUG } from "@glimmer/env";
import { assert, warn } from "@ember/debug";
import {
  applyMutableValueTransformer,
  withTransformerErrorHandling,
} from "discourse/lib/transformer";
import type {
  SelectOption,
  SelectOptionLike,
} from "discourse/ui-kit/select/-internals/engine/select-option";
import {
  attachSelectTextResolver,
  DEFAULT_SELECT_TEXTS,
  forAllTextNotices,
  isCoreTextKey,
  kindTextLayers,
  RECIPE_TEXT_KEYS,
  REQUIRED_SELECT_TEXTS,
  type SelectKindTexts,
  SelectTextNotices,
  SelectTextResolver,
  selectTextResolver,
  type SelectTexts,
  type SelectTextWrapper,
} from "discourse/ui-kit/select/-internals/engine/select-texts";
import type {
  SelectControl,
  SelectEngineInit,
  SelectRecord,
  SelectValue,
} from "discourse/ui-kit/select/select-engine";

/** A loader whose answers, plain or awaited, list options. */
function wrapLoader(load: Loader, wrap: Wrap): Loader {
  return (query, request) => {
    const result = load(query, request);
    return isThenable(result)
      ? Promise.resolve(result).then((answer) => wrapAnswer(answer, wrap))
      : wrapAnswer(result, wrap);
  };
}

/** Whether a value is a promise or another thenable, which callers then await. */
export function isThenable<T>(value: T | Promise<T>): value is Promise<T> {
  return (
    typeof value === "object" &&
    value !== null &&
    typeof (value as PromiseLike<unknown>).then === "function"
  );
}

/** A loader's answer with its entries as options; any other shape is left for the source to judge. */
function wrapAnswer<T>(answer: T, wrap: Wrap): T {
  if (Array.isArray(answer)) {
    return answer.map(wrap) as T;
  }
  const options = (answer as { options?: unknown } | null)?.options;
  if (Array.isArray(options)) {
    return { ...answer, options: options.map(wrap) };
  }
  return answer;
}

/** Names captured when a select is constructed. */
export interface SelectNames {
  /** The select's recipe or family. */
  kind: string | undefined;
  /** The select's call site, also used by its menu. */
  identifier: string | undefined;
}

/** Live data shared by the customization points. */
export interface SelectCustomizationContext extends SelectNames {
  /** Data published by the recipe. */
  kindContext: object;
  /** Data published by the call site. */
  instanceContext: object;
}

/** What a content step receives. */
export interface SelectContentContext extends SelectResolvedContext {
  /** The current query. */
  filter: string;
  /** The normalized controlled value. */
  value: SelectValue;
  /** The live select handle; only read it while building content. */
  control: SelectControl;
}

/** Core presentation values that customizations may override. */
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
  /** An additive lock: a later customization cannot remove it. */
  disabled?: boolean;
}

/** How a select's value can be emptied; see {@link SelectPresentationConfig.clearMode}. */
export type SelectClearMode = "never" | "keyboard" | "button";

/** Every {@link SelectClearMode}, for validating a value from a template. */
export const SELECT_CLEAR_MODES: readonly SelectClearMode[] = [
  "never",
  "keyboard",
  "button",
];

/** The call site's presentation arguments, read before customizations. */
export interface SelectPresentationArgs extends SelectPresentationConfig {
  /** Id of the caller's visible caption, which names the control instead of `texts.ariaLabel`. */
  ariaLabelledBy?: string;
  /** Icon marking the held options, or `false` for no marker in a single select. */
  selectedIcon?: string | false | null;
}

/** Core and declared recipe values, resolved together into an immutable snapshot. */
export type SelectConfig = Readonly<
  SelectPresentationConfig & Record<string, unknown>
>;

/** Runtime customization data after config resolution. */
export interface SelectResolvedContext extends SelectCustomizationContext {
  /** The resolved core and recipe values at invocation time. */
  config: SelectConfig;
}

/** Core keys reserved from recipe declarations, including keys with no base value. */
const CORE_CONFIG_KEYS = new Set<keyof SelectPresentationConfig>([
  "caretIcon",
  "iconOnly",
  "texts",
  "searchIcon",
  "loadingStatus",
  "icon",
  "showCaret",
  "clearMode",
  "noneOption",
  "ariaRequired",
  "disabled",
]);

/** Texts a wrapper can never change: the required texts, and the none row's and loading status's. */
const UNWRAPPABLE_TEXTS = new Set([
  ...REQUIRED_SELECT_TEXTS,
  "noneLabel",
  "loadingLabel",
]);

/** The text inputs of one resolution, read live by the engine. */
export interface SelectTextInputs {
  /** The recipe's `@kindTexts`. */
  kindTexts: SelectKindTexts | undefined;
  /** The call site's `@texts`. */
  texts: SelectTexts | undefined;
  /** The recipe's `@kindTextWrappers`. */
  wrappers: Readonly<Record<string, SelectTextWrapper | undefined>> | undefined;
  /** Whether the select holds several values. */
  multiple: boolean;
  /** Whether a visible caption names the control, so `ariaLabel` may be empty. */
  labelledBy: boolean;
}

/** Whether a key is an engine or core recipe text spelled with different case. */
function isCaseMissOfKnownText(key: string): boolean {
  const lower = key.toLowerCase();
  return [...Object.keys(DEFAULT_SELECT_TEXTS), ...RECIPE_TEXT_KEYS].some(
    (known) => known.toLowerCase() === lower
  );
}

/** Config steps read upstream state only, avoiding selection and presentation cycles. */
export interface SelectConfigContext extends SelectCustomizationContext {
  /** The normalized controlled value. */
  value: SelectValue;
  /** The live select handle; only read it while resolving config. */
  control: SelectControl;
}

/** The attributes an attributes step adds to an option's element; fresh for every evaluation. */
export interface SelectOptionAttributes {
  /** Classes appended to the core classes; falsy entries are ignored. */
  classes: (string | false | null | undefined | 0)[];
  /** An explicit tooltip; a record's own title is never used implicitly. */
  title: string | undefined;
}

/** State of the option whose attributes are being set. */
export interface SelectOptionAttributesContext extends SelectResolvedContext {
  /** The option, with its settings. */
  option: SelectOption;
  /** The record behind the option. */
  record: SelectRecord;
  /** Whether the option's value is held. */
  selected: boolean;
  /** Whether activation is disabled. */
  disabled: boolean;
}

/** What a load step receives; it runs once per query. */
export interface SelectLoadContext extends SelectResolvedContext {
  /** The query's shallow snapshot of the caller's `@loadContext`. */
  loadContext: Readonly<Record<string, unknown>>;
  /** The query being loaded. */
  filter: string;
  /** The live select handle. */
  control: SelectControl;
}

/** The proposed selection, before the controlled consumer is called. */
export interface SelectChangeContext extends SelectResolvedContext {
  /** The proposed value, coerced to the source's id types. */
  value: SelectValue;
  /** Best-effort resolved records, with the select's single/multiple arity. */
  records: SelectRecord | SelectRecord[] | null;
  /** The live select handle, shared with content callbacks. */
  control: SelectControl;
}

/** A content step replaces the options passed to the following step. */
type Content = (
  options: SelectOption[],
  context: SelectContentContext
) => SelectOptionLike[];
/** An attributes step mutates the option's attributes; its return value is ignored. */
type OptionAttributes = (
  attributes: SelectOptionAttributes,
  context: SelectOptionAttributesContext
) => void;
/** A config step returns a partial over an immutable snapshot of the values so far. */
type Config = (
  current: SelectConfig,
  context: SelectConfigContext
) => (Partial<SelectPresentationConfig> & Record<string, unknown>) | void;
/** The loader a load step receives and returns. */
type Loader = NonNullable<SelectEngineInit["load"]>;
/** Turns what a list, a step or a loader returned into an option. */
type Wrap = (entry: SelectOptionLike) => SelectOption;
/** A load step wraps or replaces the previous loader. */
type Load = (load: Loader, context: SelectLoadContext) => Loader;
/** Continues a change; only its first call before the middleware returns counts. */
type Next = () => void;
/** Change middleware: call `next` before returning to continue, or skip it to veto. */
type Change = (next: Next, context: SelectChangeContext) => void;

/** Declare-only builder, valid only during its synchronous setup. */
export interface SelectCustomizationSpec {
  /** Appends a content step. */
  content(callback: Content): void;
  /** Appends a step adding classes and a title to each option's element. */
  optionAttributes(callback: OptionAttributes): void;
  /** Appends a step resolving core and declared recipe config. */
  config(callback: Config): void;
  /** Appends a loader step. */
  load(callback: Load): void;
  /** Appends change middleware. */
  change(callback: Change): void;
}

/** A setup has per-select closure state and may only register synchronous declarations. */
type Setup = (spec: SelectCustomizationSpec, names: SelectNames) => unknown;

/** The mutable value passed to the single select transformer. */
export interface SelectCustomizationRegistry {
  /** Registers a setup for every select. */
  forAll(setup: Setup): void;
  /** Registers a setup for an exact kind. */
  forKind(kind: string, setup: Setup): void;
  /** Registers a setup for an exact call-site identifier. */
  forIdentifier(identifier: string, setup: Setup): void;
}

/** Isolated declarations from one setup; committed only when the setup succeeds. */
class Declarations {
  /** Content steps, in declaration order. */
  content: Content[] = [];

  /** Option attributes steps, in declaration order. */
  optionAttributes: OptionAttributes[] = [];

  /** Config steps, in declaration order. */
  config: Config[] = [];

  /** The tier of each config step: 0 for `forAll`, 1 for `forKind`, 2 for `forIdentifier`. */
  configTiers: number[] = [];

  /** Loader steps, in declaration order. */
  load: Load[] = [];

  /** Change middleware, in declaration order. */
  change: Change[] = [];
}

/** The text layers of one config resolution, lowest first, and every set entry merged. */
class SelectTextLayers {
  readonly layers: SelectTexts[] = [];

  /** Without a prototype, so a text of any name is an ordinary entry. */
  readonly merged: Record<string, unknown> = Object.create(null);

  push(layer: SelectTexts): void {
    this.layers.push(layer);
    for (const [key, entry] of Object.entries(layer)) {
      if (entry !== null && entry !== undefined) {
        this.merged[key] = entry;
      }
    }
  }
}

/** Collects sealed, per-select declarations and isolates each runtime invocation. */
export default class SelectCustomizations {
  /** Only declarations from successful setups reach the runtime points. */
  #steps = new Declarations();

  /** Recipe schema is captured once; base values are read live during resolution. */
  #kindOptionKeys: string[];

  /** Text keys the recipe declares, captured once like its config keys. */
  #kindTextKeys: Set<string>;

  /** Texts the recipe wraps, captured once; the wrappers themselves are read live. */
  #wrapperKeys: string[];

  #names: SelectNames;

  /** each text notice is given once per select, however often its config resolves again. */
  #notices = new SelectTextNotices();

  /** Collects all registrations before running matching setups in tier order. */
  constructor(
    names: SelectNames,
    kindConfig?: Record<string, unknown>,
    textSchema: {
      kindTexts?: SelectKindTexts;
      kindTextWrappers?: Readonly<Record<string, unknown>>;
    } = {}
  ) {
    assert("DSelect: @kindConfig requires @kind", !kindConfig || !!names.kind);
    assert(
      "DSelect: @kindTexts requires @kind",
      !textSchema.kindTexts || !!names.kind
    );
    assert(
      "DSelect: @kindTextWrappers requires @kind",
      !textSchema.kindTextWrappers || !!names.kind
    );
    this.#names = names;
    this.#kindOptionKeys = Object.keys(kindConfig ?? {});
    this.#kindTextKeys = new Set(
      kindTextLayers(textSchema.kindTexts)
        .flatMap((layer) => Object.keys(layer))
        .filter((key) => !isCoreTextKey(key))
    );
    this.#wrapperKeys = Object.keys(textSchema.kindTextWrappers ?? {});
    if (DEBUG) {
      for (const key of this.#kindOptionKeys) {
        assert(
          `DSelect: @kindConfig key "${key}" collides with a core option`,
          !CORE_CONFIG_KEYS.has(key as keyof SelectPresentationConfig)
        );
      }
      for (const key of this.#kindTextKeys) {
        const collision = Object.keys(DEFAULT_SELECT_TEXTS).find(
          (core) => core.toLowerCase() === key.toLowerCase()
        );
        assert(
          `DSelect: @kindTexts key "${key}" collides with the core text "${collision}"; text keys are case-sensitive`,
          !collision
        );
      }
      for (const key of this.#wrapperKeys) {
        assert(
          `DSelect: @kindTextWrappers can't wrap "${key}", a text that must never be empty`,
          !UNWRAPPABLE_TEXTS.has(key)
        );
      }
    }
    const tiers: Setup[][] = [[], [], []];
    let sealed = false;
    const register = (tier: number, setup: Setup, target?: string): void => {
      if (sealed) {
        throw new Error("Select customization registry is sealed");
      }
      if (tier > 0 && (typeof target !== "string" || !target.length)) {
        throw new Error(
          "Select customization target must be a non-empty string"
        );
      }
      if (
        tier === 0 ||
        (tier === 1 && target === names.kind) ||
        (tier === 2 && target === names.identifier)
      ) {
        tiers[tier]!.push(setup);
      }
    };
    const registry: SelectCustomizationRegistry = {
      forAll: (setup) => register(0, setup),
      forKind: (kind, setup) => register(1, setup, kind),
      forIdentifier: (identifier, setup) => register(2, setup, identifier),
    };
    try {
      applyMutableValueTransformer("select-customizations", registry);
    } finally {
      sealed = true;
    }

    tiers.forEach((setups, tier) => {
      for (const setup of setups) {
        this.#setup(setup, names, tier);
      }
    });
  }

  /**
   * Chains valid arrays, retaining the previous options when a step fails. Each step sees options:
   * a record a step returns is wrapped with no settings, whatever an input held for it.
   *
   * @param options - The options entering the first step.
   * @param context - What every step receives.
   * @param wrap - Turns a returned entry into an option.
   */
  applyContent(
    options: SelectOption[],
    context: SelectContentContext,
    wrap: Wrap
  ): SelectOption[] {
    let current = options;
    for (const step of this.#steps.content) {
      const previous = current;
      current =
        withTransformerErrorHandling(() => {
          const result = step(previous, context);
          assert(
            "DSelect: content customization must return an array",
            Array.isArray(result)
          );
          return Array.isArray(result) ? result.map(wrap) : previous;
        }) ?? current;
    }
    return current;
  }

  /** Keeps mutations made before an attributes step fails, then continues the remaining steps. */
  applyOptionAttributes(
    context: SelectOptionAttributesContext
  ): SelectOptionAttributes {
    const attributes: SelectOptionAttributes = {
      classes: [],
      title: undefined,
    };
    for (const step of this.#steps.optionAttributes) {
      withTransformerErrorHandling(() => step(attributes, context));
    }
    return attributes;
  }

  /**
   * Chains valid loader functions, retaining the previous loader on failure. Every loader a step
   * receives answers with options, so a step reads settings the steps inside it gave.
   *
   * @param load - The caller's loader.
   * @param context - What every step receives.
   * @param wrap - Turns a returned entry into an option.
   */
  applyLoad(load: Loader, context: SelectLoadContext, wrap: Wrap): Loader {
    if (!this.#steps.load.length) {
      return load;
    }
    load = wrapLoader(load, wrap);
    for (const step of this.#steps.load) {
      const previous = load;
      load =
        withTransformerErrorHandling(() => {
          const result = step(previous, context);
          assert(
            "DSelect: load customization must return a function",
            typeof result === "function"
          );
          return typeof result === "function"
            ? wrapLoader(result, wrap)
            : previous;
        }) ?? load;
    }
    return load;
  }

  /**
   * Resolves core and recipe keys in tier order, keeping snapshots immutable and locks additive.
   * Texts merge per entry instead: each step adds a layer, and every snapshot carries a resolver
   * over the layers it has seen.
   */
  resolveOptions(
    base: SelectPresentationConfig,
    kindConfig: Record<string, unknown> | undefined,
    context: SelectConfigContext,
    textInputs: SelectTextInputs
  ): SelectConfig {
    const declared: SelectPresentationConfig & Record<string, unknown> = {
      ...base,
      ...Object.fromEntries(
        this.#kindOptionKeys.map((key) => [key, kindConfig?.[key] ?? undefined])
      ),
      texts: undefined,
    };
    const wrappers = Object.fromEntries(
      this.#wrapperKeys.map((key) => [key, textInputs.wrappers?.[key]])
    );
    const texts = new SelectTextLayers();
    for (const layer of kindTextLayers(textInputs.kindTexts)) {
      texts.push(this.#textLayer(layer, null));
    }
    texts.push(this.#textLayer(textInputs.texts, "@texts"));
    let current = this.#configSnapshot(declared, texts, wrappers, textInputs);
    this.#steps.config.forEach((step, index) => {
      const previous = current;
      const partial = withTransformerErrorHandling(
        () => step(previous, context),
        () => undefined
      );
      if (!partial || typeof partial !== "object" || Array.isArray(partial)) {
        return;
      }
      const next = { ...current };
      for (const key of Object.keys(partial)) {
        // `undefined` keeps the value below, as if the key were left out.
        if (key === "texts" || partial[key] === undefined) {
          continue;
        }
        if (
          !CORE_CONFIG_KEYS.has(key as keyof SelectPresentationConfig) &&
          !this.#kindOptionKeys.includes(key)
        ) {
          if (DEBUG) {
            warn(`DSelect: unknown config customization key "${key}"`, false, {
              id: "discourse.d-select.unknown-config",
            });
          }
          continue;
        }
        const keepsNever: boolean =
          key !== "clearMode" ||
          current.clearMode !== "never" ||
          partial.clearMode === "never" ||
          textInputs.multiple;
        assert(
          `DSelect: an extension set \`clearMode\` on a \`@clearMode="never"\` select, which ` +
            'must keep its value. Return nothing for it when `current.clearMode` is "never".',
          keepsNever
        );
        // Production skips the change the assert reports, so the value is still kept.
        if (!keepsNever) {
          continue;
        }
        Object.assign(next, {
          [key]:
            key === "disabled"
              ? !!current.disabled || !!partial.disabled
              : partial[key],
        });
      }
      texts.push(
        this.#textLayer(
          partial.texts,
          "a customization",
          this.#steps.configTiers[index] === 0
        )
      );
      current = this.#configSnapshot(next, texts, wrappers, textInputs);
    });
    assert(
      `DSelect: an extension set \`clearMode\` to ${String(current.clearMode)}; it must be ` +
        SELECT_CLEAR_MODES.map((mode) => `"${mode}"`).join(", ") +
        ".",
      current.clearMode === undefined ||
        SELECT_CLEAR_MODES.includes(current.clearMode)
    );
    const clearMode =
      current.clearMode && SELECT_CLEAR_MODES.includes(current.clearMode)
        ? current.clearMode
        : "keyboard";
    const keepsValue = clearMode === "never" && !textInputs.multiple;
    // The call site's own arguments are checked before customizations run, so a conflict
    // here comes from an extension.
    assert(
      'DSelect: an extension set `noneOption` on a `@clearMode="never"` select, which must ' +
        'keep its value. Return nothing for it when `current.clearMode` is "never".',
      !keepsValue || !current.noneOption
    );
    const noneOption = !keepsValue && !!current.noneOption;
    const loadingStatus = !!current.loadingStatus;
    let iconOnly = current.iconOnly;
    if (iconOnly && !selectTextResolver(current)!.explicit("ariaLabel")) {
      if (DEBUG) {
        warn(
          "DSelect: iconOnly requires an ariaLabel text and is ignored without one",
          false,
          {
            id: "discourse.d-select.icon-only-without-label",
          }
        );
      }
      iconOnly = false;
    }
    if (iconOnly && !current.icon) {
      if (DEBUG) {
        warn(
          "DSelect: iconOnly requires an icon and is ignored without one",
          false,
          {
            id: "discourse.d-select.icon-only-without-icon",
          }
        );
      }
      iconOnly = false;
    }
    if (
      clearMode !== current.clearMode ||
      noneOption !== current.noneOption ||
      loadingStatus !== current.loadingStatus ||
      iconOnly !== current.iconOnly
    ) {
      current = this.#configSnapshot(
        {
          ...current,
          clearMode,
          noneOption,
          loadingStatus,
          iconOnly,
        },
        texts,
        wrappers,
        textInputs
      );
    }
    return current;
  }

  /**
   * Runs the change middleware around `defaultStep`. Each middleware must call `next()` before it
   * returns, or the change is vetoed. Errors from later steps or the consumer reach the caller
   * unreported.
   */
  runChange(defaultStep: () => void, context: SelectChangeContext): void {
    const run = (index: number): void => {
      const step = this.#steps.change[index];
      if (!step) {
        defaultStep();
        return;
      }
      let called = false;
      let returned = false;
      let downstreamError = null as { error: unknown } | null;
      const next: Next = () => {
        if (returned) {
          if (DEBUG) {
            warn(
              "DSelect: a change customization called next() after it returned, so the change was dropped. Call it before returning.",
              false,
              { id: "discourse.d-select.late-change-next" }
            );
          }
          return;
        }
        if (called) {
          return;
        }
        called = true;
        try {
          run(index + 1);
        } catch (error) {
          downstreamError = { error };
          throw error;
        }
      };
      try {
        step(next, context);
      } catch (error) {
        if (downstreamError?.error === error) {
          throw error;
        }
        withTransformerErrorHandling(() => {
          throw error;
        }, next);
      } finally {
        returned = true;
      }
    };
    run(0);
  }

  /**
   * Copies nested caret state and the merged texts, so freezing a snapshot never freezes
   * caller-owned data, then attaches a resolver over the text layers seen so far.
   */
  #configSnapshot(
    config: SelectPresentationConfig & Record<string, unknown>,
    texts: SelectTextLayers,
    wrappers: Readonly<Record<string, unknown>>,
    textInputs: SelectTextInputs
  ): SelectConfig {
    const snapshot = {
      ...config,
      texts: Object.freeze({ ...texts.merged }) as SelectTexts,
      caretIcon:
        typeof config.caretIcon === "object" && config.caretIcon !== null
          ? Object.freeze({ ...config.caretIcon })
          : config.caretIcon,
    };
    const required = new Set(REQUIRED_SELECT_TEXTS);
    if (textInputs.labelledBy) {
      required.delete("ariaLabel");
    }
    if (config.noneOption) {
      required.add("noneLabel");
    }
    if (config.loadingStatus) {
      required.add("loadingLabel");
    }
    attachSelectTextResolver(
      snapshot,
      new SelectTextResolver({
        layers: texts.layers,
        wrappers: wrappers as Record<string, SelectTextWrapper | undefined>,
        kind: this.#names.kind,
        identifier: this.#names.identifier,
        multiple: textInputs.multiple,
        notices: this.#notices,
        required,
      })
    );
    return Object.freeze(snapshot);
  }

  /**
   * One layer of texts, frozen, with unknown keys left out. They assert in development for a
   * call site or a customization, except in `forAll`, where a key may belong to a kind this
   * select isn't, so it warns once. A recipe's own layer (`source` null) never warns.
   */
  #textLayer(
    texts: unknown,
    source: string | null,
    forAll = false
  ): SelectTexts {
    const layer: Record<string, unknown> = Object.create(null);
    if (!texts || typeof texts !== "object" || Array.isArray(texts)) {
      return Object.freeze(layer) as SelectTexts;
    }
    for (const [key, entry] of Object.entries(texts)) {
      if (this.#isKnownText(key)) {
        layer[key] = entry;
        continue;
      }
      if (!DEBUG || source === null || (forAll && RECIPE_TEXT_KEYS.has(key))) {
        continue;
      }
      const message = `DSelect: ${source} sets the unknown text "${key}". Known texts are the engine's and those of kind "${this.#names.kind ?? "(none)"}": ${[...Object.keys(DEFAULT_SELECT_TEXTS), ...this.#kindTextKeys].join(", ")}. Old names: noResultsLabel is noResults, minimumLabel is minimum, maximumLabel is maximum.`;
      if (forAll && !isCaseMissOfKnownText(key)) {
        forAllTextNotices().warn(
          message,
          "discourse.d-select.texts-unknown-key",
          key
        );
      } else {
        assert(message, false);
      }
    }
    return Object.freeze(layer) as SelectTexts;
  }

  #isKnownText(key: string): boolean {
    return isCoreTextKey(key) || this.#kindTextKeys.has(key);
  }

  /** Seals even failed setups and discards every declaration they made. */
  #setup(setup: Setup, names: SelectNames, tier: number): void {
    const pending = new Declarations();
    let sealed = false;
    const append = <T>(list: T[], callback: T): void => {
      if (sealed) {
        throw new Error("Select customization spec is sealed");
      }
      if (typeof callback !== "function") {
        throw new Error("Select customization callback must be a function");
      }
      list.push(callback);
    };
    const spec = new Proxy<SelectCustomizationSpec>(
      {
        content: (callback) => append(pending.content, callback),
        optionAttributes: (callback) =>
          append(pending.optionAttributes, callback),
        load: (callback) => append(pending.load, callback),
        change: (callback) => append(pending.change, callback),
        config: (callback) => append(pending.config, callback),
      },
      {
        get(target, key, receiver) {
          if (!Object.hasOwn(target, key)) {
            throw new Error(
              `Unknown select customization spec member: ${String(key)}`
            );
          }
          return Reflect.get(target, key, receiver);
        },
      }
    );
    const succeeded = withTransformerErrorHandling(() => {
      try {
        const result = setup(spec, { ...names });
        if (isThenable(result)) {
          // A rejected async setup must not also escape as an unhandled rejection.
          void Promise.resolve(result).catch(() => {});
          throw new Error("Select customization setup must be synchronous");
        }
        return true;
      } finally {
        sealed = true;
      }
    });
    if (succeeded) {
      this.#steps.content.push(...pending.content);
      this.#steps.optionAttributes.push(...pending.optionAttributes);
      this.#steps.config.push(...pending.config);
      this.#steps.configTiers.push(...pending.config.map(() => tier));
      this.#steps.load.push(...pending.load);
      this.#steps.change.push(...pending.change);
    }
  }
}
