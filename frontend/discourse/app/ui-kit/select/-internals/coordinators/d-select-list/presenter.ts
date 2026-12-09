import { bind } from "discourse/lib/decorators";
import type { DRovingFocusEntry } from "discourse/ui-kit/modifiers/d-roving-focus";
import SelectPresenterBase, {
  type OptionsPresenter,
  type SelectPresenterArgs,
} from "discourse/ui-kit/select/-internals/coordinators/select-presenter-base";
import type SelectEngine from "discourse/ui-kit/select/select-engine";

/** Presentation for `DSelectList`, an always-open searchable select. */
export default class DSelectListPresenter
  extends SelectPresenterBase
  implements OptionsPresenter
{
  #canSeed: () => boolean;
  #engine: SelectEngine;
  #usesDirectFocus: () => boolean;

  /** @param options - The engine, the host's arguments, and the focus state the list reads. */
  constructor(options: {
    /** The headless selection engine. */
    engine: SelectEngine;
    /** Reads the hosting component's live arguments. */
    getArgs: () => SelectPresenterArgs;
    /** Whether focus, query and selection limits permit automatic entry. */
    canSeed: () => boolean;
    /** Whether this session moves real focus through the list for a touch screen reader. */
    usesDirectFocus: () => boolean;
  }) {
    super(options);
    this.#engine = options.engine;
    this.#canSeed = options.canSeed;
    this.#usesDirectFocus = options.usesDirectFocus;
  }

  /**
   * Whether focus stays on the filter field while the cursor moves through options. Off when a
   * touch screen reader moves real focus.
   */
  get usesActiveRoving(): boolean {
    return !this.#usesDirectFocus();
  }

  /**
   * Where the cursor goes when the list mounts: nowhere when the list may not seed it, else the
   * selected option or the first one.
   */
  get entryFocus(): DRovingFocusEntry {
    if (!this.#canSeed() || this.#usesDirectFocus()) {
      return "none";
    }
    return this.shouldActivateSelected ? "selected-or-none" : "first";
  }

  /** The search field's prompt. */
  get searchPlaceholderText(): string {
    return this.#engine.text("searchPlaceholder");
  }

  /** Reconciles when focus ownership or cap eligibility changes, as well as the query. */
  @bind
  rovingItemsKey(): string {
    return `${this.#engine.queryKey}:${this.#canSeed()}`;
  }
}
