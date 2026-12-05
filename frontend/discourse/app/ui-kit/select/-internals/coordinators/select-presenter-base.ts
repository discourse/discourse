import { bind } from "discourse/lib/decorators";
import { INPUT_DELAY } from "discourse/lib/environment";
import type { DRovingFocusEntry } from "discourse/ui-kit/modifiers/d-roving-focus";
import type { SelectPresentationConfig } from "discourse/ui-kit/select/-internals/engine/customizations";
import type SelectEngine from "discourse/ui-kit/select/select-engine";

/** Presentation contract shared by every options body. */
export interface OptionsPresenter {
  /** Delay only re-filtered loads. */
  debounceFor(previous: unknown, next: unknown): number;
  /** Delay before a changed filter loads. */
  readonly filterDebounceDelay: number;
  /** Whether source failures offer retry. */
  readonly retryable: boolean;
  /** Whether focus stays on the controller. */
  readonly usesActiveRoving: boolean;
  /** Cursor policy when the list mounts. */
  readonly entryFocus: DRovingFocusEntry;
  /** Whether Up and Down wrap around at the ends of the list. */
  readonly wrapsNavigation?: boolean;
  /** Whether the list has no search field, so a typed letter moves to an option starting with it. */
  readonly isStatic?: boolean;
  /**
   * What typing is for, while nothing is typed; empty when there is nothing to say. `listed`
   * tells a list with options from an empty one.
   */
  typeHint(filter?: string, listed?: boolean): string;
  /** Whether activation is blocked. */
  readonly isLocked: boolean;
  /** Field used for fallback row labels. */
  readonly labelField: string;
  /** Identity that triggers cursor reconciliation. */
  rovingItemsKey(items: readonly unknown[]): unknown;
}

/** Live arguments common to select presentations. */
export interface SelectPresenterArgs extends SelectPresentationConfig {
  /** Field used for fallback labels. */
  labelField?: string;
  /** Locks editing while retaining focusability. */
  readonly?: boolean;
  /** Whether source failures offer retry. */
  retryable?: boolean;
  /** Delay for filter changes. */
  debounce?: boolean | number;
  /** Id of the caller's visible caption, which names the control instead of `ariaLabel`. */
  ariaLabelledBy?: string;
}

/** The filter of a list load context, which `DAsyncContent` hands back untyped. */
function filterOf(context: unknown): string | undefined {
  return (context as { filter?: string } | undefined)?.filter;
}

/** Presentation shared by popup and inline selects. */
export default class SelectPresenterBase {
  #engine: SelectEngine;
  #getArgs: () => SelectPresenterArgs;

  constructor(options: {
    /** The headless selection engine. */
    engine: SelectEngine;
    /** Reads the hosting component's live arguments. */
    getArgs: () => SelectPresenterArgs;
  }) {
    this.#engine = options.engine;
    this.#getArgs = options.getArgs;
  }

  /**
   * Whether the cursor enters on the held option. This outranks first-row entry and so also
   * applies to `button`, whose "wait for the user" rule exists to avoid pre-highlighting an
   * *arbitrary* row — the user's own choice is not one.
   *
   * Excluded while filtering (the first match is what Enter should take, not a row the user
   * already holds) and for a multi-select, where activating a selected row would make Enter
   * call `deselect` and silently drop a value.
   */
  get shouldActivateSelected(): boolean {
    return (
      !this.#engine.multiple &&
      this.#engine.hasValue &&
      this.#engine.filter === ""
    );
  }

  /** Whether the resolved disabled option prevents opening or mutation. */
  get isDisabled(): boolean {
    return this.#engine.config.disabled ?? false;
  }

  get isReadonly(): boolean {
    return this.#getArgs().readonly ?? false;
  }

  get isLocked(): boolean {
    return this.isDisabled || this.isReadonly;
  }

  /** Whether there is no search field. */
  get isStatic(): boolean {
    return false;
  }

  /** A source error offers a retry action unless a consumer opts out. */
  get retryable(): boolean {
    return this.#getArgs().retryable ?? true;
  }

  /**
   * How long a filter change waits before the list asks the source, in milliseconds. Defaults to
   * the input delay for a server-backed source (`engine.isAsync`) whose loader last answered with
   * a promise, so a client source or a loader that answers synchronously never waits; a consumer
   * can force a delay with `true`/a number or disable it with `false`.
   */
  get filterDebounceDelay(): number {
    const debounce =
      this.#getArgs().debounce ??
      (this.#engine.isAsync && !this.#engine.answersSynchronously);
    return debounce === true ? INPUT_DELAY : debounce || 0;
  }

  /**
   * The built-in limit hint, or `undefined` when neither bound applies. At-max wins over
   * below-min so a `minimum > maximum` misconfiguration still reads sensibly. Rendered in the
   * panel's top zone (a sibling of the list, not inside it), so it never competes with the
   * footer or an error body for the same edge.
   */
  get limitMessage(): string | undefined {
    let message = "";
    if (this.#engine.atMaximum) {
      message = this.#engine.text("maximum", { count: this.#engine.maximum });
    } else if (this.#engine.belowMinimum) {
      message = this.#engine.text("minimum", {
        count: this.#engine.minimum,
        selected: this.#engine.selectedCount,
      });
    }
    return message || undefined;
  }

  get labelField(): string {
    return this.#getArgs().labelField ?? "name";
  }

  /** Id of the caller's visible caption, when it names the control. */
  get ariaLabelledBy(): string | undefined {
    return this.#getArgs().ariaLabelledBy;
  }

  /** The combobox and listbox name; `undefined` when empty, so no empty `aria-label` renders. */
  get ariaLabelText(): string | undefined {
    return this.#engine.text("ariaLabel") || undefined;
  }

  /** The text shown while nothing is held. */
  get placeholder(): string {
    return this.#engine.text("placeholder");
  }

  /** What typing is for. Nothing at the limit, where a new value could not be taken. */
  @bind
  typeHint(filter?: string, listed = false): string {
    return filter || this.isStatic || this.#engine.atMaximum
      ? ""
      : this.#engine.text("typeHint", {
          creates: this.#engine.creates,
          listed,
        });
  }

  /**
   * The list debounce forwarded to `DAsyncContent`. Only a filter change waits: a reveal or a
   * reload keeps the query the reader is looking at, so it fetches at once.
   */
  @bind
  debounceFor(previous: unknown, next: unknown): number {
    return filterOf(previous) !== filterOf(next) ? this.filterDebounceDelay : 0;
  }
}
