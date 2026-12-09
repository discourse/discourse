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

  get usesActiveRoving(): boolean {
    return !this.#usesDirectFocus();
  }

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
